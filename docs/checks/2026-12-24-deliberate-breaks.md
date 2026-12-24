# Deliberate breaks, 24 Dec 2026

145 breaks in the server's code about money, access and who is told: one at a time, against every test file that runs
that line, on the code of e798f80b1 (the line numbers are of that day). A sample, not every line. No fault in the app
was found, only missing tests.

- 115 are noticed by a test.
- 14 were noticed by none and have a test now (#1637, #1706).
- 16 nobody can notice: another rule gives the same result.

## Has a test now (14)

| File | Line | Break | Test |
|---|---|---|---|
| `app/jobs/money_watch_job.rb` | 52 | a filter left out | #1637 |
| `app/services/admin/student_payments.rb` | 41 | a condition left out | #1637 |
| `app/services/coach/requests.rb` | 278 | a filter left out | #1637 |
| `app/services/group_classes/details.rb` | 73 | a refusal or early return left out | #1637 |
| `app/services/lesson_links/page.rb` | 510 | a filter left out | #1706 |
| `app/services/packages/buy.rb` | 117 | only the first of two reasons | #1637 |
| `app/services/packages/buy.rb` | 637 | a step left out | #1637 |
| `app/services/payments/card_grace.rb` | 125 | an upper or lower limit left out | #1637 |
| `app/services/payments/charge.rb` | 174 | a refusal or early return left out | #1637 |
| `app/services/payments/save_card.rb` | 30 | a refusal or early return left out | #1637 |
| `app/services/payments/taken_early.rb` | 196 | a step left out | #1637 |
| `app/services/push.rb` | 109 | a filter left out | #1706 |
| `app/services/reminders/run.rb` | 78 | a step left out | #1706 |
| `app/services/requests/book.rb` | 340 | a refusal or early return left out | #1637 |

## Nobody can notice (16)

| File | Line | Break |
|---|---|---|
| `app/jobs/books_job.rb` | 62 | an upper or lower limit left out |
| `app/jobs/card_charges_job.rb` | 97 | a refusal or early return left out |
| `app/services/admin/staff_list.rb` | 46 | a refusal or early return left out |
| `app/services/chat/links.rb` | 34 | a filter left out |
| `app/services/coach/lesson_credit.rb` | 153 | a refusal or early return left out |
| `app/services/coach/student_history.rb` | 38 | a filter left out |
| `app/services/group_classes/monthly.rb` | 28 | only the second of two conditions |
| `app/services/package_links/page.rb` | 299 | a refusal or early return left out |
| `app/services/payments/chargeback.rb` | 308 | an upper or lower limit left out |
| `app/services/payments/lost_permissions.rb` | 61 | a filter left out |
| `app/services/payments/sandbox_checks.rb` | 224 | a refusal or early return left out |
| `app/services/payments/taken_early.rb` | 91 | only the second of two reasons |
| `app/services/payments/taken_early.rb` | 155 | only the second of two conditions |
| `app/services/payments/unpaid.rb` | 75 | only the first of two reasons |
| `app/services/payouts/outcome.rb` | 74 | an upper or lower limit left out |
| `app/services/push/night.rb` | 29 | only the second of two conditions |

## Noticed (115)

| File | Line | Break |
|---|---|---|
| `app/jobs/books_job.rb` | 38 | a step left out |
| `app/jobs/class_payments_job.rb` | 70 | a refusal or early return left out |
| `app/jobs/money_watch_job.rb` | 45 | a filter left out |
| `app/models/card_dispute.rb` | 61 | only the first of two conditions |
| `app/models/card_payment.rb` | 46 | a filter left out |
| `app/models/card_refund.rb` | 58 | a filter left out |
| `app/models/class_month.rb` | 55 | a refusal or early return left out |
| `app/services/admin/account_switches.rb` | 47 | a step left out |
| `app/services/admin/change_lesson.rb` | 120 | only the first of two reasons |
| `app/services/admin/class_people.rb` | 38 | a refusal or early return left out |
| `app/services/admin/out_of_reach.rb` | 35 | a filter left out |
| `app/services/admin/staff_list.rb` | 28 | a refusal or early return left out |
| `app/services/admin/staff_list.rb` | 34 | a step left out |
| `app/services/admin/student_payments.rb` | 35 | only the first of two reasons |
| `app/services/admin/students.rb` | 177 | a filter left out |
| `app/services/admin/students.rb` | 208 | a condition left out |
| `app/services/admin/verification.rb` | 15 | a step left out |
| `app/services/admin/verification.rb` | 17 | a refusal or early return left out |
| `app/services/banners.rb` | 16 | a refusal or early return left out |
| `app/services/banners.rb` | 26 | a refusal or early return left out |
| `app/services/chat/links.rb` | 46 | a condition left out |
| `app/services/coach/close_account.rb` | 205 | a condition left out |
| `app/services/coach/lesson_credit.rb` | 69 | only the first of two conditions |
| `app/services/coach/lesson_details.rb` | 477 | a condition left out |
| `app/services/credits.rb` | 52 | a condition left out |
| `app/services/credits/said.rb` | 20 | a condition left out |
| `app/services/credits/settle.rb` | 55 | an upper or lower limit left out |
| `app/services/credits/settle.rb` | 61 | only the second of two reasons |
| `app/services/credits/settle.rb` | 104 | a condition left out |
| `app/services/disagreements/give_back.rb` | 146 | a filter left out |
| `app/services/disagreements/give_back.rb` | 183 | a refusal or early return left out |
| `app/services/emails/cancelled.rb` | 46 | a refusal or early return left out |
| `app/services/emails/cancelled.rb` | 72 | a refusal or early return left out |
| `app/services/emails/price_change.rb` | 32 | a step left out |
| `app/services/emails/urgent.rb` | 110 | a filter left out |
| `app/services/emails/urgent.rb` | 120 | only the first of two conditions |
| `app/services/emails/urgent.rb` | 268 | only the second of two reasons |
| `app/services/emails/urgent_class.rb` | 87 | a condition left out |
| `app/services/google_calendar/disconnect.rb` | 75 | a step left out |
| `app/services/group_classes/details.rb` | 269 | a refusal or early return left out |
| `app/services/group_classes/join.rb` | 249 | only the first of two conditions |
| `app/services/group_classes/late_cancel.rb` | 41 | a step left out |
| `app/services/group_classes/page.rb` | 105 | a condition left out |
| `app/services/group_classes/page.rb` | 642 | a refusal or early return left out |
| `app/services/group_classes/page.rb` | 891 | a condition left out |
| `app/services/group_classes/settle.rb` | 26 | a filter left out |
| `app/services/identity/change_password.rb` | 26 | a step left out |
| `app/services/identity/inactive.rb` | 42 | a filter left out |
| `app/services/import/v1/cards.rb` | 111 | a refusal or early return left out |
| `app/services/import/v1/cards.rb` | 156 | a refusal or early return left out |
| `app/services/import/v1/cards.rb` | 232 | a refusal or early return left out |
| `app/services/lesson_links/confirm.rb` | 134 | a step left out |
| `app/services/lesson_links/create.rb` | 39 | a condition left out |
| `app/services/lesson_links/page.rb` | 378 | only the second of two conditions |
| `app/services/lesson_links/page.rb` | 529 | a condition left out |
| `app/services/lessons/cancel_by_student.rb` | 92 | only the first of two conditions |
| `app/services/lessons/cancel_by_student.rb` | 110 | a refusal or early return left out |
| `app/services/lessons/cancel_by_student.rb` | 132 | a condition left out |
| `app/services/lessons/cancel_by_student.rb` | 144 | a step left out |
| `app/services/lessons/payment.rb` | 20 | a condition left out |
| `app/services/no_shows/answer.rb` | 54 | a step left out |
| `app/services/packages/buy.rb` | 292 | a step left out |
| `app/services/packages/buy.rb` | 512 | a step left out |
| `app/services/packages/pay_back.rb` | 98 | a step left out |
| `app/services/packages/renew.rb` | 91 | only the first of two conditions |
| `app/services/packages/renew.rb` | 376 | a step left out |
| `app/services/packages/renewals.rb` | 58 | only the first of two conditions |
| `app/services/parent_links.rb` | 127 | a filter left out |
| `app/services/payments/airwallex.rb` | 65 | a refusal or early return left out |
| `app/services/payments/ask_approvals.rb` | 28 | only the first of two conditions |
| `app/services/payments/ask_approvals.rb` | 44 | a refusal or early return left out |
| `app/services/payments/card_grace.rb` | 112 | a refusal or early return left out |
| `app/services/payments/charge.rb` | 180 | a condition left out |
| `app/services/payments/charge.rb` | 249 | a filter left out |
| `app/services/payments/chargeback.rb` | 60 | a filter left out |
| `app/services/payments/chargeback.rb` | 150 | a filter left out |
| `app/services/payments/place_hold.rb` | 109 | a refusal or early return left out |
| `app/services/payments/place_hold.rb` | 164 | a step left out |
| `app/services/payments/send_refund.rb` | 36 | a condition left out |
| `app/services/payments/send_refund.rb` | 117 | a step left out |
| `app/services/payments/taken_early.rb` | 276 | a condition left out |
| `app/services/payments/unpaid.rb` | 48 | a refusal or early return left out |
| `app/services/payments/unpaid.rb` | 64 | a refusal or early return left out |
| `app/services/payouts/approve.rb` | 51 | a filter left out |
| `app/services/payouts/approve.rb` | 80 | a refusal or early return left out |
| `app/services/payouts/hold.rb` | 14 | a refusal or early return left out |
| `app/services/payouts/hold.rb` | 20 | a step left out |
| `app/services/payouts/outcome.rb` | 97 | a step left out |
| `app/services/promo_codes.rb` | 41 | only the second of two conditions |
| `app/services/promo_codes/uses.rb` | 30 | a step left out |
| `app/services/push.rb` | 247 | only the first of two conditions |
| `app/services/push/night.rb` | 20 | only the second of two conditions |
| `app/services/push/night.rb` | 34 | a refusal or early return left out |
| `app/services/push/words.rb` | 239 | a refusal or early return left out |
| `app/services/push/words.rb` | 299 | a refusal or early return left out |
| `app/services/push/words.rb` | 397 | a condition left out |
| `app/services/push/words/classes.rb` | 71 | a condition left out |
| `app/services/push/words/classes.rb` | 116 | a refusal or early return left out |
| `app/services/push/words/lessons.rb` | 25 | a refusal or early return left out |
| `app/services/push/words/lessons.rb` | 46 | a condition left out |
| `app/services/push/words/lessons.rb` | 253 | a refusal or early return left out |
| `app/services/push/words/money.rb` | 102 | a refusal or early return left out |
| `app/services/push/words/money.rb` | 248 | a condition left out |
| `app/services/push/words/money.rb` | 270 | only the second of two reasons |
| `app/services/push/words/people.rb` | 83 | a condition left out |
| `app/services/reminders/briefing.rb` | 122 | a step left out |
| `app/services/reminders/coming.rb` | 169 | a step left out |
| `app/services/retention.rb` | 33 | a filter left out |
| `app/services/reviews/write.rb` | 75 | a step left out |
| `app/services/reviews/write.rb` | 83 | a filter left out |
| `app/services/student/other_plans.rb` | 20 | a refusal or early return left out |
| `app/services/student/other_plans.rb` | 42 | a refusal or early return left out |
| `app/services/student_no_shows.rb` | 26 | only the first of two conditions |
| `app/services/student_no_shows.rb` | 35 | a step left out |
| `app/services/switched_off.rb` | 281 | a step left out |

