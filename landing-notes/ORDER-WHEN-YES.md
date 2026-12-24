# When Joshua answers: the order of the drafts, and what each conflict needs

**Which draft is ready, who read it, who brings main in and who can land at the same time: `LANDING.md`, which is newer. This page says how each clash is settled.**

**Lanes: this file is generated, and what is written into it by hand is lost. Add your lines to `swarm/s16/ORDER-others.md` instead: they come in here whole.**

Rehearsed on 23 Dec 2026, 18:02 to 18:12 UTC, on main `981ed3171` (with #1311), on the local branch `rehearsal/s16-groups`:
41 of the 42 drafts in one branch. It is never pushed and never merged. #1134 (M141) is the one left out, because it is being
repaired. To see how a conflict was settled:

    git log --first-parent --merges --oneline 981ed3171..rehearsal/s16-groups     # "rehearse #1118 M130"
    git show --remerge-diff <commit>                                              # only what was settled by hand

**An answer decides, not this page.** Take only the drafts whose question he answered as built. "All as recommended, but P22 any
staff" means every row here except #1027, which is then closed. Bring main in before each one, because main moves fast.

## The orders that matter most

1. **#1099, then #1134 (M141), then #1546 (M148).** Each stands on the one before.
2. **#1197 (M122), then #1198 (M133), then #1199 (M116).** All three change `card_grace.rb`. #1198 takes out lines that #1197 needs (`DAYS`, `ends_at`), and Git does it
   without a conflict: put them back.
3. **#1318 (M179) before #1292 (M159).**
4. **#1320 before #1555 (M178).**
5. **#979 before #1118.** #937 clashes with both in many files, so whichever comes second takes main in. The draft for M227 will stand on #937.
6. **#1135 (M126) before #1158 (M127).** #1217 before #1237 (M158).
7. **#1537 (Q58) and one sentence on the privacy page, in the same hour.** The sentence isn't in the draft. "All as recommended" doesn't cover Q58, nor S107 (#1571).
8. **#1108 and #1180 first of all.** Main books the whole S$80 for a S$50 class within 5 minutes.

#1170 (M123) needs no answer any more, because nobody can have a paid month: close it.

## What stops nearly every one: the list of questions

`docs/decisions-to-check.md` has a new order since #1311, and each draft still takes its row out of the old tables.

1. Take **main's** file whole: `git checkout origin/main -- docs/decisions-to-check.md`.
2. Take the question's row out of its table in "Start here", and take its number out of **"... are built already and wait only for your
   yes"** (near the top of "Start here"; its count goes down too).
3. Lower the counts at the top of "Start here": how many answers are needed, how many hold something up, and how many "all as recommended" settles.
4. At the question's own entry further down, add the draft's line: "Answered: yes, as recommended. Built." The drafts of M116,
   M124 and M126 to M130 take the whole entry out instead.
5. One docs change for all of them at the end is less work than 41 times steps 2 to 4. Then step 1 is all each draft needs.

`docs/roadmap.md` (#979, #1027, #1036): take main's file too, and mark the number "Answered" in the same docs change.
`backend/db/schema.rb`: keep the newest version line, and every new column. `python3 schema.py` does the line.

**Don't trust `adj.py` alone.** It settles neighbouring lines, and here it was wrong in 5 files (marked ⚠ below). Two of them
didn't parse, and three would have. Read every file it calls "ok".

## The order: not money

A group's drafts can go in as soon as that group is answered. "Needs" is what has to be on main first.

### Group 1. These hold something up

| Pull request | Question | Needs | Conflicts, and how each is settled |
|---|---|---|---|
| #1048 | P26, camera sentence | | the list only |
| #959 | Q17, "I'm 18 or over" | | `docs/requirements.md` with #964 (below) |
| #1063 | Q18, word filter | | the list only |

### Group 3. The move from the old app (M116, M122 and M133 are money: below)

| Pull request | Question | Needs | Conflicts, and how each is settled |
|---|---|---|---|
| #964 | Q16, a parent takes the login over | before the import runs; migration `20261223153000` | With #959: `router.dart`, `_beforeHome` keeps both lines. `docs/requirements.md`, "Not decided yet": both answered lines go, only the terms' words stay |
| #1201 | Q37, a code for a login with no password | read `password_not_carried` in the import's report first: if it is 0, close this one | With #964, `identity/password_reset.rb`: only `private_class_method :resettable?`. `tell` and `cut_live` stay open to others: "Change password" on main and `ParentTakesOver` call them |
| #1130 | Q26, credit ends soon | migration `20261223161000` | `package_credits_job.rb`: main now runs each sweep as a `step`, so add `step("credit_ends_soon") { Credits::EndsSoon.sweep(now: now) }`. `notification.rb`: main's `over?`, and the draft's second half in `over_at`. `docs/requirements.md`: take out "Not covered yet: telling a student their credit is about to expire" |
| #1173 | P34, "New student" | repaired, main is in | none on 23 Dec, 21:10 UTC: the 18 conflicts are settled in its head. If main moves: `firstNameOf` everywhere in the app (it ends in main's `shortName`), `Copy.hi(...)` in emails, and main's sentences otherwise |
| #1066 | Q24, "About" | | `blocked_words_test.rb`: main's new helper and test, and the draft's test under its longer name. `docs/api/README.md`: one long line, both changes (`words.py`) |
| #1148 | Q29, close for a while | migration `20261223235000` | `give_class_places_job.rb`: both sentences. `routes.rb`: main's `app_versions` block and the draft's `pauses`. `card_charges_job_test.rb`, `card_holds_job_test.rb`: all the tests. With #1158, `class_payments_job.rb`: `PlaceMoneyBack.call` first, then `let_go(now)` |

### Group 4. People's details and signing in

| Pull request | Question | Needs | Conflicts, and how each is settled |
|---|---|---|---|
| #1270 | P37, stay signed in | #1269 first (its commit is inside) | With #964, `session_controller.dart`: keep `_ranOut`, and #964's words above `closed` |
| #993 | P20, remove an added parent | | the list only |
| #1165 | Q28 and P28, both parents are told | | `edit_details.rb` and `change_lesson.rb`: main's `by_hicoach:` in place of the draft's `quiet:`, also inside `tell_other_parents`. `notification.rb` and its test: `lesson_place_changed` and `child_lesson_changed`. `join.rb`: main's loop with `classes_there`, then the draft's block with `OtherParents`. `cancel_by_student.rb`: main's line with `cost_line`, then `OtherParents.tell_of`. `words_test.rb`: every entry |
| #1027 | P22, only approvers | | `account_switches.rb`: `approver_line` first, then main's two lines with `field: :reason` |
| #1151 | P23, own name | | `docs/requirements.md`: both. ⚠ `your_name_screen.dart`: the draft's `on Object catch`, and none of main's old `catch` lines |
| #1045 | P25, place in the message | | the list only |
| #1216 | P30, link hides the child | | none |
| #1053 | P29, no WhatsApp while blocked | | `docs/api/README.md`: one long line (`words.py`) |
| #1041 | P24, terms on the sign-in box | | the list only |
| #1036 | P21, searches out of addresses | | `coaches/show.html.erb`: main's "Booking page" link with its `unless`, the draft's two links by `person:`. ⚠ `students/show.html.erb`: main's `cut_short` line, with `admin_lessons_path(person: user.id)` in it, and not the draft's paragraph. `docs/requirements.md`: main's three lines, with the draft's change |

### Group 5. Smaller things

| Pull request | Question | Needs | Conflicts, and how each is settled |
|---|---|---|---|
| #1065 | Q21, a lesson is back on | | the list only |
| #1067 | Q22, a class closed by itself | after #1065 | `emails/cancelled.rb`: `coach_holiday_removed` in KINDS, and `too_few starter` in CLASS_REASONS. `emails/show.html.erb`: one sentence with both. `docs/requirements.md`: both lines (`words.py`) |
| #1139 | Q27, what became of a request | after #1065 and #1067 | `emails.rb`: the draft's sentence, then main's about `ReportAlert`. `emails/cancelled.rb`: the two's KINDS and reasons, with `.concat(Answered::KINDS)`. `emails/show.html.erb`: one sentence with all of them |

## The order: money

**None of these goes in on Joshua's yes alone. Each also needs its reviewer's "safe" for exactly the head it has then.** No pull
request below has a review or a comment that says so on GitHub, so the lead's own notes are the only place to look. The heads
in this table are those of 18:14 UTC: use the list near the end of this page. Bringing main in, or settling one of these conflicts, makes a new head, and a reviewer reads that again.

| Order | Pull request | Head | Question | Needs | Conflicts, and how each is settled |
|---|---|---|---|---|---|
| **Group 2, classes** | | | | | |
| 1 | #979 | `b38f7feae` | M129 | clashes with #937 (not on main): `no_shows/answer.rb`, `report.rb`, `settle.rb`, `subscriptions.rb`, `no_show_words.rb`, `group_class_place.rb`. Not rehearsed | the list only |
| 2 | #1118 | `1ef973a08` | M130 | after #979; migration `20261223214500` | `settle.rb`: nobody is charged while either report waits. `weather_stop.rb`: both conditions. `detail_reads.rb`: `:accepted_no_shows` and both reports. ⚠ `page.rb`, `weather_line`: nothing when `@group_class.missed_by_coach?`, then the weather's three lines for all `my_places`; and keep the whole of `weather_button`. `docs/api/README.md`: both rows. `docs/requirements.md`: "A student's weather report isn't built for a class" goes |
| 3 | #1159 | `9a445408d` | M147 | | none |
| 4 | #1303 | `9e115865f` | M163 and M164 | migration `20261224011500` | `settle.rb`: `WasHeld.unknown?` after the two reports. `group_classes_controller.rb`: `was_held` above `private`. `details.rb`: its sentence first. **Nothing in the conflict shows this one:** `WasHeld.unknown?` also needs `!group_class.missed_by_coach?` once #979 is in, or a class the coach agreed he missed stands under "was this class held?" |
| **The bank took money too early** | | | | | |
| 5 | #1135 | `3d687c7f1` | M126 | migration `20261223221500`, **the same file as in #1158**: whichever goes second brings main in first | `disagreements/page.rb`: main's `refunds`, which reads `earned_refunds`. `taken_early.rb`: `too_little?` less what went back; main's `came_back_line` with `to_card:` and no `words`. `disputes/_package.html.erb`: `all_refunds` with main's `refund.label`. `docs/requirements.md`: the draft's, with main's case of credit that pays for the whole lesson: that S$10 goes back too |
| 6 | #1158 | `494bf53ec` | M127 | after #1135 | ⚠ `left_over_payment.rb`, the words at the top: #1135's, and none of the draft's old second line. `urgent_class.rb`: `PlaceMoneyBack.line` or "Nothing was charged.", with main's `for_everyone` lines |
| | #1134 | `99716795d` | M141 | rebuilt by lane 3, **not rehearsed**. **After #1099** and #937 | It names the same words `ONLY_TO_BE_HELD` where #1158 says `ONLY_HELD` (`left_over_payment.rb`, `sync.rb`): keep one name. Its text says "nothing is decided (M127)" for a place given up: M127 decides it |
| 7 | #1319 | `c84f06b13` | M172 | | `docs/requirements.md`: #1158's paragraph, then the draft's last sentence |
| **A slow bank, a dispute** | | | | | |
| 8 | #1129 | `acdbad895` | M157 part 1 | migration `20261223220000` | `removed_payout.rb`: `open_disputes` reads `CardDispute.still_open.of_coach(@coach).reject(&:nothing_bought?)`, `dispute_open?` stays the draft's (`notes-1190-1215.md`). The test: both sets |
| 9 | #1257 | `808d1a88c` | M128 | | the list only |
| **Credit and codes** | | | | | |
| 11 | #1292 | `1959680f9` | M159 | **after #1318** | `booking_pages_controller.rb`: main's `credit_with:` and the draft's `steps(book)`. ⚠ `student/app/booking.rb`, `asking`: one line with main's `none_line:` and the draft's `steps(book)`. `reviewer_sign_ins.rb`: main's longer LESSONS, the draft's comment. `booking_test.rb`: both tests |
| 12 | #1217 | `796bb3456` | M158 part 1 | #1220 is in main; migration `20261224010000` | `charge_after_all.rb`: the draft's comment and main's `shortcut` |
| 13 | #1237 | `9b6d0013a` | M158 part 2 | after #1217 and #1236 (not on main yet); #1220 is in main | With #1257, `credits/settle.rb`: `bought` from `Packages::Kept.purchase_id`, and `given_for` |
| 14 | #1126 | `4b51ed82b` | M135 and M4 | | With #1217 and #1237, `credits/settle.rb`, `reserve`: first `still_booked`, then `wanted = ...` |
| 15 | #1115 | `27e30ad75` | M145 | a new head at 18:13, main brought in: rehearsed with the head before it, `c1c4e9016` | `credits.rb`: `expired_pays_coach?` and `taken_once_free?`. `credits/settle.rb`, `call`: `bought`, `given_for`, `lenders`; then `CreditGivenBack.follow`, then the draft's `lenders` block. **For the reviewer:** with M128 both can take the same weather credit back, one because the bank has the money and one because the lesson isn't paid. No test has both |
| 16 | #1258 | `29807dca7` | M124 | after #1135 and #1257 | `chargeback.rb`: `taken.first.card_payment` with `hicoach_paid?`; `failed` from `earned_refunds`, then the draft's `late`; `hour` and `late_note` both in the note; `earned_refunds` where the draft reads `card_refunds` |
| **Group 3, the move** | | | | | |
| 17 | #1197 | `b60149cee` | M122 | clashes with #1167 and #830 (the lead looks at those) | the list only |
| 18 | #1198 | `8e6d01893` | M133 | after #1197 | `card_grace.rb`: keep both. **Git takes `DAYS = 14` and `ends_at` out without a conflict, and M122 still needs them** (its 2 weeks), so put them back. `add_by`: the declined card first, then `card_ended:`. The `select` with `on?` goes. `emails/urgent.rb`: one `why_card`, with `no_card` in it. `card_grace_test.rb`: "after the 2 weeks a lesson not yet reminded gets none" goes, M122's tests stay |
| 19 | #1199 | `ca93bcd02` | M116 | after #1198 | `card_grace.rb`: `DAYS` and `PAID_AT_ONCE_HOURS`; `never_asked` goes (M133). `docs/api/README.md`: one long line (`words.py`) |

If only some of these are answered yes, a conflict that names the other draft doesn't come up.

## Afterwards, in one docs change

- `docs/decisions-to-check.md`: rows, counts and "Built already", as at the top of this page.
- `docs/roadmap.md`: the same numbers answered in "Questions for Joshua".
- `docs/requirements.md`: "waits for Joshua" goes from each rule that went in.
- `backend/app/services/emails.rb`, the first lines: "for a lesson or class that is cancelled or back on".

## Drafts that hold another pull request inside them

#1217 and #1237 hold #1220 and #1236, #1134 holds #1099, and #1270 holds all of #1269. They hold the head of the day they were made, so once
the inner one is on main, bring main in and take main's side of the inner one's lines.
#1171 is in main since 18:58 (Joshua pressed Allow in session 9). Eight are left.

## What the rehearsal's tests found (nothing in the conflicts showed these)

Run on `rehearsal/s16-groups` (41 drafts on main 981ed3171), 23 Dec, 18:14 to 19:14 UTC:
the 88 server test files the drafts touch, 1,639 tests: 13 faults. `flutter analyze`: clean. The 12 app test files they touch: 2 faults.
All are explained, and those of the repairs below that say "tried" were made on the rehearsal branch and passed.

**All of these are repaired inside the drafts themselves now, or are with their owners.** State of 24 Dec, 01:20 UTC.

| Draft | What was wrong | Now |
|---|---|---|
| **#1257** (M128) | Its `given_back` took the place of the one for lessons, so every notice about credit given back failed | Renamed `of_a_lesson`. Tried on 808d1a88c: 196 tests, 0 failures. Lane 15 pushed it, with main in: **e8b43a132, a new head that lane 22 must read** |
| **#1118** (M130) | The coach got no notice of a rain report in a class | Repaired by lane 15. Its own test files at c9916dfbb: 77 tests, 0 failures. Lane 15 has pushed newer heads since: see the table of heads |
| #1126 (M135) | A test failed about every second time | Repaired and pushed, 889b2d420. **Read as safe at 4b51ed82b; the new head differs by those 2 test lines only.** Lane 16 owns it. Since #1220 it clashes with main in `credits/settle.rb`, `reserve`: first main's `still_booked`, then the draft's `wanted = ...`. That makes one more head to read |
| #1173 (P34) | "the student books the court" | Capital there, and in two lines about weekly lessons. Pushed: `52a1fcc93`. 320 server and 241 app tests of its files, 0 failures at the end. |
| #1216 (P30) | Its test expected an old title | Lane 23: e1266c776, 53 tests, 0 failures |
| #959 (Q17) with #1148 | A new person was asked "I'm 18 or over" and then told that HiCoach is closed | #959 asks last, so the two go together without a conflict. Pushed: ad224673d |
| #1148 (Q29) | Three things main had moved on: the app's sign-in has its own lock now, holds are let go after asking Airwallex about approvals, and coaches have one more address for hours | All follow the switch. Pushed: bafffa4c0. **The holds one touches money: lane 3 reads it** |
| #1151 with #1066 | Two rows in Settings with one icon, and a row off the test's screen | "Your name" has a badge now, and its tests scroll. Pushed: 7dec7f6f6. #1066 needs nothing |

**One thing can't be put in a draft ahead of time.** #1148's test wants every address that changes something decided, and refuses names that don't exist yet.
So whichever of these goes in second adds, in `backend/test/integration/paused_test.rb`, list `STAYS`:
- with #1118: `agree_weather decline_weather` to `"api/v1/coach/group_classes"`, and `"api/v1/student/class_weather_reports" => %w[create]`, `"web/class_weather_reports" => %w[create]`
- with #964: `parent` to `"api/v1/me"` and to `"web/accounts"`
- on every main after 22:10 UTC, for the new "Change password": `create` to `"api/v1/passwords"` and `update` to `"web/passwords"`
- The thirteen newer drafts below add no such address. #1550, #1565, #1566 and #1554 weren't looked at for this.

**#1392 (P48, "Payments") with #1320: found by the rehearsal, repaired in #1392.** The Payments page didn't know the money HiCoach sends back for a
bank's enquiry, so Sarah read S$80 paid although S$80 went back, and 12 tests of `money_goes_back_test.rb` failed. #1392 now reads #1320's two columns once
they are there (`try(:refunded_cents)`), so the two can go in in either order. Once both are in, `try` can become a plain call. Tested on the rehearsal branch, where both are in: 79 tests, 6,472 checks, 0 failures; the 12 that failed all pass.

## Pairs that go wrong together (lane 3, 22:35 UTC)

Git joins some of these without a word. The second one of each pair adds what is named. Lane 3's table has the newest state.

| Pair | What the second one must add |
|---|---|
| #1134 and #1356 | `payments/charge.rb`, `call`: ask `TakenEarly.too_little?` only when `TakenEarly.for?(@lesson)`. Without it, class money taken early is never charged. **Repaired in #1356** at 0f3004f44 |
| #1257 and #1320 | `credit_given_back.rb`, `takes_all?`: compare the larger of the disputed amount (when the bank has the money) and `dispute.refunded_cents` with `payment.charged_cents`. `chargeback.rb`, `record_refund`: `CreditGivenBack.settle(dispute.card_payment, now: @now)` after `settle_all`, inside the lock, and return `dispute.reload`. Without them the student has the S$80 and the hour. The notice needs words that don't say the bank took the money |
| #979 and #1118 | `group_classes/page.rb` is joined into a file that doesn't load. `weather_line` returns nil when `my_places` is empty or `@group_class.missed_by_coach?`, and otherwise `WeatherStop.student_line(...) \|\| waiting_weather_line \|\| declined_weather_line(my_places)`. `weather_button` must still have its `end` |
| #979 and #1303 | `WasHeld.unknown?` also needs `!group_class.missed_by_coach?` |
| #1134 and #1158 | `PlaceMoneyBack.line` also counts money still kept for a place that has nothing to pay now |
| #1135 or #1158, with main's #1369 | `RefundedByHand.cents` takes off left-over money only when it has no `card_refund_id` |
| #1258, with main's #1369 | `LateGiveBack` asks Airwallex what was refunded by hand before it decides, as `Decide` does. **Repaired in #1258** at bcd0a6b7f |
| #1429 and #1198 | A moved student gets `card_stopped` and `lesson_card_missing` within minutes. **Repaired in #1429** at 0b4b9b634: `CardGrace` doesn't ask on the day `card_stopped` was sent |
| #1134 and #1319 | Money taken from one parent when the place is the other parent's by then. **Repaired in #1134** at cb7151393 |

## Who read what

- **Lane 3's table is the truth for the money drafts it reads:** `drafts-read.md`. A verdict counts only for the head it names.
- Lane 3 has the branches of #1130, #1197, #1199, #1115, #1429 and #1134 now. Nobody else pushes there. Order: #1197, #1198, #1199.
- Heads of lane 3, looked up on GitHub at 00:00 UTC on 24 Dec: #1134 cb7151393, #1356 0f3004f44, #1197 ebb7ec9cf, #1130 d7bcc68db, #1429 0b4b9b634, #1258 bcd0a6b7f, #1320 ae81559ac, #1118 ebeebae98, #1199 b938012e2, #1115 2563f5edc, #1442 9bb20b322. #1134, #1356 and #1442 are lane 3's own or rebuilt by it, and **nobody else has read them**.
- #1130 (Q26): right at d7bcc68db, with main in. Its sweep is its own `step("credit_ends_soon")` in `PackageCreditsJob`, and its `expires_on` line stands in main's `over_at` in `notification.rb`.
- #1134 (M141): was not ready at 99716795d; lane 3 rebuilt it. Its verdict is in lane 3's table.
- #1126 (M135): **read as safe at 4b51ed82b; the new head 889b2d420 differs by 2 lines of one test only.** Lane 16.
- #1159: right at 8f93d2320, needs main again. #1158, #1118, #1135, #1318, #1258: read by others.
- #1148 (Q29): lane 3 reads it at bafffa4c0.

## The thirteen newer drafts, rehearsed together

#1318, #1320, #1334, #1336, #1337, #1354, #1356, #1362, #1391, #1392, and three that came later: #1429 (M170), #1430 (M171), #1442 (M167, the same question as M155).
Merged in one branch, `rehearsal/s16-ten`, on main of 21:12 UTC. Never pushed, never merged.

**Tests:** server, the test files these drafts touch: 626 runs, 10,407 assertions, 12 failures, all from one cause, #1392 with #1320 (above; repaired in #1392 since).
App: `flutter analyze` clean, 289 tests passed. Not run: whole suites, a browser, a phone. #1488 and #1527 to #1540 came later and weren't in it.

| Pull request | Question | Needs | Conflicts |
|---|---|---|---|
| #1362 | website: home page's cancelling rule | **live at once** | none |
| #1354 | website: the menu | **live at once** | none |
| #1391 | P51 | | none |
| #1392 | P48 | | With #1151, `web/home/account.html.erb`: one list, with #1392's `:receipt` row after the card and #1151's `:person` row before WhatsApp |
| #1337 | P1, M211 | | none |
| #1336 | P40 | | With #1337, `admin/shared/_account_switch.html.erb`: #1336's sentences, "Google or Apple sign-in" in both of its lists, then #1337's line `closed-number` |
| #1334 | Apple Pay and Google Pay, off | **not a yes of Joshua alone: "not before session 7 and Joshua have looked"** | none; the steps for Joshua are Z |
| #1356 | M166 | money | With #1126, `packages/pay_owed.rb`: #1356's `use(...)`, and #1126's `PromoCodes::Uses.settle(lesson, now: now)` as the last line inside `self.use`. With #1134 and #1158, `payments/sync.rb`: #1356's block, then the other's constant in `why_not`. With #1221, `taken_early.rb` |
| #1318 | M179 | money | With #1303, `card_charges_job.rb`, `owe`: both conditions, `!MadeLonger.at(lesson) && !missed_by_holds_check?(lesson)`, and both in the comment |
| #1320 | a rule he decided (the coach pays); its text asks for a money reviewer | money; migration `20261223214000` | `payments/chargeback.rb`. With #1135: #1135's two lines for `sent` and `failed`, then `sent += dispute.refunded_cents`. With #1257: both comments; its `settle_all`, and #1257's `CreditGivenBack.settle` and `dispute.reload` after it. With #1258: `sent +=` first, then `late, failed = ...`. **Not rehearsed with tests: a reviewer reads these three** |
| #1429 | M170 | money words | docs only |
| #1430 | M171 | money words | With #1429, "keep both" in five files: `notification.rb`, `notice_names.rb`, `notification_test.rb`, `words_test.rb`, `docs/api/README.md` |
| #1488 | M168 | money words | Came last, not in the rehearsal. No conflict with main or with any other waiting draft |
| #1442 | M155 and M167 | money | `docs/` only here. With #1173 (`lesson_detail_lines.rb`), #1197 (`lesson_card_money.rb`) and #1237 (`lesson_page.rb`): seen, not settled |

`docs/requirements.md` and `docs/api/README.md` have very long lines. `python3 wordmerge.py <file>`, run while the
conflict stands, settles them sentence by sentence and prints what it can't.

`chargeback.rb`, `sync.rb`, `card_charges_job.rb` and `pay_owed.rb` above were settled on paper, from trying each pair. No test has run on those pairs.

## Drafts that wait for Joshua, against other open pull requests

From trying every pair at 19:25 UTC. Documents, `schema.rb` and files that already clash with main are left out.

| When this goes into main | these drafts get a conflict |
|---|---|
| #1221 | #1356 (taken_early.rb); #1237 (payment.rb); #1217 (payment.rb); #1158 (left_over_payment.rb); #1134 (left_over_payment.rb) |
| #1312 | #1237 (lesson_page.rb); #1197 (card_holds_job.rb); #1159 (urgent_class.rb, place_lost.rb, words.rb); #1158 (urgent_class.rb); #1134 (class_payments_job.rb, place_lost.rb) |
| #1295 | #1320 (disputes_controller.rb); #1158 (disagreements_controller.rb); #1135 (disagreements_controller.rb); #1129 (disputes_controller.rb) |
| #1305 | #1303 (settle.rb); #1148 (renew_test.rb); #1118 (settle.rb); #979 (settle.rb) |
| #1142 | #1303 (show.html.erb); #1118 (class_no_show.dart); #1036 (lessons_controller.rb); #979 (no_show_words.rb) |
| #937 | #1303 (group_classes_controller.rb, switched_off.rb); #1258 (disagreement.rb, lesson_details.rb, disagreement_screen.rb and 1 more); #1118 (group_classes_controller.rb, for_lesson_or_class.rb, group_class_place.rb and 15 more); #979 (group_class_place.rb, detail_reads.rb, details.rb and 6 more) |
| #1099 | #1165 (place_lost.rb); #1159 (urgent_class.rb, place_lost.rb); #1158 (urgent_class.rb); #1135 (left_over_payment.rb) |
| #1353 | #1139 (show.html.erb); #1118 (show.html.erb); #1067 (show.html.erb); #1065 (show.html.erb) |
| #1141 | #1303 (details.rb); #1118 (details.rb); #979 (details.rb) |
| #1310 | #1334 (card_screen.rb); #1237 (lessons.rb) |
| #1220 | #1237 (charge_after_all.rb); #1126 (settle.rb) |
| #1268 | #1217 (pay_back.rb); #1130 (money.rb) |
| #1180 | #1158 (left_over_payment.rb, release_hold.rb); #1134 (left_over_payment.rb) |
| #1108 | #1158 (left_over_payment.rb); #1134 (left_over_payment.rb) |
| #1072 | #1118 (class_no_show.dart); #979 (no_show_words.rb) |
| #1365 | #1337 (social_login.rb) |
| #1359 | #1334 (student_card_screen.dart) |
| #1364 | #1319 (card_payment.rb) |
| #1318 | #1303 (card_charges_job.rb) |
| #1348 | #1292 (booking_pages_controller.rb, booking.rb, booking_page.rb) |
| #1369 | #1258 (give_back.rb) |
| #1350 | #1237 (lessons.rb) |
| #1306 | #1197 (lesson_detail_lines.rb) |
| #1368 | #1173 (checks.rb, people.rb) |
| #1196 | #1151 (student_account_test.dart) |
| #1357 | #1148 (base_controller.rb) |
| #1355 | #1148 (class_payments_job.rb) |
| #1300 | #1135 (disagreements_controller.rb) |
| #1325 | #1045 (lesson_links_test.rb) |
| #1123 | #1036 (lessons_controller.rb) |
| #1327 | #979 (page.rb) |
| #1307 | #979 (settle.rb, no_show_test.rb) |
| #1301 | #979 (no_show_words.rb, no_show_test.rb) |
| #1351 | #964 (base_controller.rb) |
| #1269 | #964 (session_controller.dart) |

## Clashes between the other open pull requests

From the other chat's list of 18:55 UTC, tried again at 19:23 UTC. #1051, #1167, #1171, #1272 and #1285 are in main since.

**With main now** (the list of questions left out): #1142 and #1196 (`student/lesson_page.rb`), #1208 (sign-in screen and its tests), #1221 (`charge_after_all.rb`),
#1220 and #1236 (`push/words/people.rb`: keep both lines), #1269 and #1357 (`sessions_test.rb`), #1109 and #1277 (`recurring.yml`), #1310 (`student/lesson_page.rb` and four
tests), #1331 (`schema.rb`), #1349 (`cancel_leave_test.rb`), #1353 (`skipped_weeks_controller.rb`), #1112 (9 files; lane 26 has main in, not pushed at 20:02), #937 (many).
The spec only: #1180, #1268, #1312.
#1141, #1276, #1298, #1306 and #1346 are clean now.

**In this order:**
- #1226, #1196, #1142
- #1243, #1268, #1212, #1295, #1320, #1360
- #1109, #1277, #1145
- #1267, #1305, #1318
- #1310, #1334, #1359
- #1339, #1348, #1296
- #1099, #1298, #1306, #1312
- #1108, #1180. #1297 after #1176. #1327 after #1196

**Text conflicts that are left:** #1243 with #1268 (`send_refund.rb`: `follow_up` moves into `by_hand!`, after the refund is marked settled); #1295 with #1320 (`disputes_controller.rb`);
#1267 with #1305 and #1099 with #1312 (`class_payments_job.rb`; the second pair also `urgent_class.rb` and `place_lost.rb`); #1310 with #1334 (`card_screen.rb`), with #1312 (`lesson_page.rb`);
#1334 with #1359 (`student_card_screen.dart`); #1296 with #1226 and #1196 (`package_links.rb`). In `docs/` only: #1226-#1196, #1196-#1327, #1243-#1212, #1243-#1320, #1295-#1360,
#1267-#1318, #1310-#1359, #1339-#1296, #1339-#1348, #1268-#1296, #1310-#1296, #1176-#1297.

**No conflict, but they break together** (from the other chat, not tried again):
- #1142 with #1196: both add a method `asked_for`. #1196 goes first, and #1142 renames its own.
- #1243 with #1212 or #1320: `money_goes_back_test.rb` needs the clock moved half an hour.
- #1298 with #1306: words in `second_parent_pages_test.rb`.
- #1099 with main since #1272: `student/payments_test.rb`.
- A branch built on one that was then squash-merged can bring the same test in twice without a conflict. The suite then stops before its first test.

**Held whole by a bigger one.** Checked: each one's head is inside the bigger one, and nothing it adds is missing there. All are open, and none is closed.
- #1141 holds #1069, #1077, #1080, #1081, #1082, #1083, #1085, #1089. When it is in main, close these eight.
- #1142 holds #1026, #1057, #1071, #1072, #1078, #1123. #1176 holds #1116. #1180 holds #1108, which goes in first.

## The newer drafts (since 23:00 UTC on 23 Dec), tried pair by pair, not rehearsed with tests

"Clashes" were found by trying each one with every other waiting draft. Files that clash with main already, `schema.rb`, `docs/api/README.md` and the list of questions are left out.
A clash of `schema.rb` is only the version line: keep the newest one, and every new column.

**Two migrations have the same number, `20261224090000`: #1546 (M148) and #1625 (Q52).** Git joins them without a word, and Rails then refuses to migrate, so the tests don't start either. **#1625 gets the new number** (the coordinator told session 9). #1546 and #1558 both add `taken_at` to disputes: the second leaves its migration out.

| Pull request | Question | Needs, and what to know | Clashes |
|---|---|---|---|
| #1527 | Q59 |  | #1130: notification.rb, notification_test.rb |
| #1528 | Q51 |  | none |
| #1529 | Q13 | Safe at 18f87bc5f. The night before the move, staff ring everybody without a card whose lesson starts before 9:00 am the next day | #1198: card_grace.rb; #1199: cutover.md; #1318: card_grace.rb; #1429: card_grace.rb |
| #1530 | Q49 | Safe at 5ade0610c. The line for the retention list goes in with it | #1596: retention.rb |
| #1534 | M221 | Repaired at fe77d89fb, needs a reader (not abca), and main | none |
| #1536 | M153 | Safe at 9a5abeb63 (session 7) | none |
| #1537 | Q58 | Safe at 07bcd7390. **Needs its own yes,** and one sentence on the privacy page in the same hour. That sentence isn't in the draft | none |
| #1538 | Q15 | docs only. A yes brings in five rules | none |
| #1539 | M216 | Being read at 65e3f9ef9 | none |
| #1540 | P47 |  | none |
| #1544 | P45 |  | #1027: requirements.md; #1550: requirements.md |
| #1546 | M148 | **After #1099 and #1134.** Head c048fd25f is being read again. With #1320: lane 6, below. It and #1558 both add `taken_at` to `card_disputes`: the second one leaves its own out | #1547: disagreements_controller.rb, requirements.md; #1135: disagreements_controller.rb, disagreements_test.rb, index.html.erb; #1158: disagreements_controller.rb, index.html.erb, index.html.erb, requirements.md, unpaid_lessons_controller.rb, urgent_class.rb; #1159: place_lost.rb, urgent_class.rb; #1165: place_lost.rb; #1319: requirements.md; #1555: chargeback.rb, disputes_controller.rb |
| #1547 | M140 | Right at cd491505a | #1134: disagreements_controller.rb; #1135: chargeback.rb, disagreements_controller.rb; #1158: disagreements_controller.rb; #1258: chargeback.rb; #1546: disagreements_controller.rb, requirements.md; #1561: disagreement.rb, disagreements_controller.rb; #1573: chargeback.rb, disagreement.rb; #1579: wallet.rb |
| #1550 | P54 | **Not ready.** Repaired at 9e15e0e0f, being read. It, #1554 and #1596 touch the same cards on the person's page | #1027: requirements.md; #1151: show.html.erb, show.html.erb; #1544: requirements.md; #1565: routes.rb; #1588: routes.rb |
| #1553 | M219 | Repaired at aeb2b1a54, session 7 reads it again | none |
| #1554 | Q54 | Read as safe at 7f1725e6c; the head is newer now, see the table of heads. With #1337: its sentence "still told the account is closed" becomes untrue | #964: access.rb; #1337: coach_account_closure.json, coach_account_closure_ready.json, data-retention.md, student_account_closure.json, student_account_closure_ready.json; #1571: application_mailer.rb, requirements.md; #1596: application_mailer.rb |
| #1555 | M178 | **After #1320:** its commits are inside, so squash #1320 first and bring main in. Needs a money reader. See lane 6, below | #1135: chargeback.rb; #1257: chargeback.rb; #1258: chargeback.rb; #1546: chargeback.rb, disputes_controller.rb; #1573: requirements.md |
| #1558 | Q20 | Rebuilt at e54c9c9a6, session 7 reads. **Not covered by "all as recommended"** | #1027: staff-handbook.md; #1148: admin.html.erb |
| #1559 | Q40 | **Not ready.** Changed at 7bef34b86 to what the page says (a disagreement stands in the morning email until it is decided); session 14 reads it | #1303: admin.html.erb; #1568: emails.rb; #1575: emails.rb; #1585: emails.rb; #1596: emails.rb |
| #1560 | M181 | Right at c737fb1eb (session 7) | none |
| #1561 | M175 | Right at 7c1832f07 (session 10). With #1613 and #1258: `give_back_join.md` | #1135: card_refund.rb, chargeback.rb, disagreements_controller.rb, page.rb; #1158: card_refund.rb; #1258: give_back.rb, page.rb; #1547: disagreement.rb, disagreements_controller.rb |
| #1565 | P53 | **Not ready.** Cut down onto #1556 at 00:30 UTC: leaving, and removal by staff with a record. Clashes with main since #1556, so it gets one more head, and that one is read | #1550: routes.rb; #1588: routes.rb |
| #1566 | M212 | Needs a money reader. See lane 6, below | none |
| #1568 | Q66 |  | #1559: emails.rb; #1575: emails.rb; #1585: emails.rb; #1596: emails.rb |
| #1571 | S107 | **Needs its own yes.** With #1554 two accounts can have one email: then this email goes only when no open account has the address. The second one of the two gets that change | #1554: application_mailer.rb, requirements.md; #1596: application_mailer.rb |
| #1572 | M173 | Right at cd64d6216. Figures by month and year only. No migration | #1579: coach_earning.rb |
| #1573 | M177 | **Not ready.** Being repaired by session 4. **Not together with #1320 before that repair** | #1135: chargeback.rb; #1258: chargeback.rb, decide.rb; #1547: chargeback.rb, disagreement.rb; #1555: requirements.md |
| #1575 | Q65 | Two commits at edbf450af, so that "also declined" can be left out if he wants less. With #1067 and #1139 `emails/cancelled.rb`, with #1559 and #1568 `emails.rb` (session 12) | #1067: cancelled.rb; #1139: cancelled.rb, requirements.md; #1559: emails.rb; #1568: emails.rb; #1585: cancelled.rb, emails.rb; #1596: emails.rb |
| #1579 | M142 | Sums safe at ef312f197 (session 7). **Needs his answer about the promo code too:** does it stay used when the hour comes back | #1547: wallet.rb; #1572: coach_earning.rb |
| #1583 | Q14 | Being checked | none |
| #1584 | M214 | Right at 715db2fc1 (session 10) | #1197: place_hold.rb |
| #1585 | Q67 | Being checked | #1067: cancelled.rb; #1139: cancelled.rb; #1559: emails.rb; #1568: emails.rb; #1575: cancelled.rb, emails.rb; #1596: emails.rb |
| #1588 | P31 | Being checked. Privacy: a copy of somebody's data | #1550: routes.rb; #1565: routes.rb |
| #1590 | D15-D17,D19 | D15, D17 and D19 only, looks, being checked. D16 is #1608, on main by itself. **Not under "all as recommended"** unless he names the D numbers | #1270: apple_calendar_widgets.dart |
| #1592 | M169 | Right at bbc36b522 | #1130: words_test.rb; #1429: words_test.rb; #1430: words_test.rb |
| #1595 | Q60 | Being checked | none |
| #1596 | P49 | Repaired at 8c5ad850e, session 14 reads. With #1554: session 12 keeps a tested diff for whichever goes second | #1585: emails.rb; #964: show.html.erb; #1336: _account_switch.html.erb; #1530: retention.rb; #1554: application_mailer.rb; #1559: emails.rb; #1568: emails.rb; #1571: application_mailer.rb; #1575: emails.rb |

**The finished changes that wait for one yes** (not drafts): #1108, #1180, #1109, #1277, #1099, #1141, #1142, #1327, #1236, #1471, #1581, in that order for the first five.
The coordinator's notes name #1141, #1142, #1236, #1327 and #1471. The others are lane 16's and lane 12's reading of what else is finished and open. #1601, the repaired test, may not need the yes: session 17 does that repair on main.

**#830** is largely in already through #1532, and clashes with main. It waits for his answer "keep it or take it out"; it isn't merged on a yes to that.

M227 (a class report for 48 hours after it) will stand on #937. Q69 waits until after the opening, and until #937 and #979 are in.

## Lane 6, 24 Dec: banks and payouts (tried with git only, no tests on the pairs)

| Pull request | Question | Needs | Conflicts, and how each is settled |
|---|---|---|---|
| #1534 | M221 | nothing; before or after #1320, both ways | `payments/chargeback.rb`, `call`: it has no conflict with #1320, #1257 or #1258. Keep its `told` for a package, and the other branch for a lesson |
| #1555 | M178 | **#1320 first** (its commits are inside); migration `20261224041500` | `payments/chargeback.rb`, `settle`: take its `due(...)`, not #1320's `[ taken, newly_refunded ].max`. With #1257, #1258 and #1135: as #1320's row says, and nothing more |
| #1566 | M212 | nothing; migration `20261224042500` | With #1129, `coach/withdraw.rb` and `disputes_controller.rb`: main's own lines, not this draft's |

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

**#1320 with #1573 (M177)** (lane 6, 24 Dec, 01:20 UTC; c1aa76d06 with 26fd987a8). Joined without the repair, the same S$40 made by hand comes off the coach twice.

- **Between the two only `docs/requirements.md` clashes:** keep #1320's lines, and #1573's version of the line "Money somebody gave back in Airwallex's web app".
- **The repair is session 4's commit 88480a1c1,** also saved as `swarm/s6/m177_refunds_join.diff`. It goes onto today's versions without a clash. Take only that commit: their branch `claude/m177-with-accepted-enquiry` holds #1320's old head and clashes in three files. Tested here on the join: 91 tests.
- **With #1555 as well** `chargeback.rb` and `schema.rb` clash. Take #1555's `settle`, which tells nobody by itself, so #1573's `tell: false` goes. The caller must then take back open withdrawals itself (`recover`), which git doesn't show. The whole file is ready: `swarm/s6/joined/chargeback_1320_1573_1555.rb`. Schema: both sets of columns, and version 2026_12_24_061500.
- #1546 on top of #1573 clashes in the same files as with #1320, and in `disagreements/index.html.erb`. All four together: not tried.

**#1320 with main:** pushed as c1aa76d06, read safe by a66 (80 stories). **#1555** stands on it as c18e2a9a6, with the reader's fault repaired; a66 reads it again. Its one migration now has two columns.

**#1534 with main** (since #1562): one comment in `packages/pay_back.rb`, above `stands`. Keep main's words with "too_late", and "at once or in parts" after "the whole payment". Below it keep `Chargeback.whole?(refund.package_purchase, taken)`: main's line with one argument breaks. **#1566 with main:** `docs/api/README.md` only, main's `package_paid_back` line and #1566's `payout_paid` line.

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
| #1585 8ca8bee3a1e9d611ad491f8cb845dc93142bd91b | Q67, email when no notice reached a phone | nothing | none with main. With #1065 (Q21), #1067 (Q22), #1139 (Q27): `emails/cancelled.rb`, `emails/show.html.erb`, spec: keep all of them. Those three clash with main already |
| #1623 942cfaff2417635c6bbb50204433b4f3d1b0d4d8 | Q68, money news in the app, one commit for each piece | nothing | none with main. #1320 and #1555 `payments/chargeback.rb`: keep their `over:` and `refunded:`, add `withdrawals: smaller.presence`, with `.compact`. #1573 same file: keep `smaller = self.class.recover(coach, @now) if taken`, then its `return unless tell`. #1534 `packages/chargeback.rb`: its `taking.include?(dispute)` with `move_wallet(dispute, purchase, now, smaller)` |
- #1624 (Q74) and #1270 (P37) change the same method of Identity::Access: the second one uses the first one's.
- Session 12 (00:58 UTC), all green, none clashes with main, none touches decisions-to-check.md: #1539 (M216), #1583 (Q14), #1575 (Q65), #1613 (M231/M232) go in in that order without a conflict. #1554 (Q54), #1596 (P49), #1613: only schema.rb's version line. #1554 with #1596: an account joined into another must not "start again" by the old Google sign-in; session 12 keeps a tested diff for whichever goes second. All six joined: 7,329 tests, 1 explained failure. Session 12 lands them itself once told.
- #1627 with #1180: one line in unpaid_lessons_controller.rb; and money under an open dispute must not pay the S$50 (session 6 writes the diff).
- #1573 with #1320: repair on branch claude/m177-with-accepted-enquiry, commit 88480a1c1.
- #1621 stands on #1109; #1277 may touch the same job file: look there when joining.
- #1442 and #1159 change the same loop and place_lost.rb: the second needs a careful join (lane 21).
- #1626 in main: #1180 needs `Unpaid.settle` and `Approval#start` to use the released payment's money again (lane 22's fix, session 16 puts it in), and #1099's `taken_for` doesn't see released payments.
- #1546 with #1558: one `taken_at` column and callback (#1558's), abca does it.


## Heads of everything that waits, 01:20 UTC

Use these, not the older ones in the tables above. Look again before merging. "With main": the files that clash with main at that minute.

| Pull request | Head | With main |
|---|---|---|
| #959 | `ad224673d` | _sign_in.html.erb, router.dart |
| #964 | `7d8a37679` | README.md, base_controller.rb, fake_api.dart, password_reset.rb, routes.rb, security_event.rb, session_controller.dart, sessions_test.rb |
| #979 | `b38f7feae` | no_show_test.rb, no_show_words.rb, report.rb, requirements.md, settle.rb |
| #993 | `0eb964fb2` | README.md |
| #1027 | `51673e7a2` | account_switches.rb |
| #1036 | `4da054e98` | base_controller.rb, index.html.erb, requirements.md, show.html.erb |
| #1041 | `39c9098df` | the list only |
| #1045 | `3bf609616` | lesson_links_test.rb, requirements.md |
| #1053 | `2fa859b0f` | README.md |
| #1063 | `1d8ec51fe` | README.md |
| #1065 | `c7bfbbaee` | cancelled.rb, requirements.md, show.html.erb |
| #1066 | `48dcc0a1b` | README.md |
| #1067 | `e1f9209c6` | cancelled_test.rb, show.html.erb |
| #1115 | `2563f5edc` | none |
| #1118 | `ebeebae98` | README.md, admin.html.erb |
| #1126 | `f54fdaa75` | none |
| #1129 | `8bbf5c20d` | disputes_controller.rb, removed_payout.rb, removed_payout_test.rb, withdraw.rb |
| #1130 | `d7bcc68db` | none |
| #1134 | `cb7151393` | index.html.erb, requirements.md, urgent_class.rb |
| #1135 | `725af0458` | card_payment.rb, index.html.erb, left_over_payment.rb, left_over_payments_controller.rb, staff-handbook.md, taken_early.rb, taken_early_test.rb |
| #1139 | `1d428b269` | emails.rb, show.html.erb |
| #1148 | `bafffa4c0` | admin.html.erb, base_controller.rb, card_charges_job.rb, card_holds_job.rb, class_payments_job.rb, cutover.md, nav_test.rb, staff-handbook.md, v1_import.rake |
| #1151 | `7dec7f6f6` | account.html.erb, staff-handbook.md |
| #1158 | `bf015447d` | chargeback.rb, dispute_evidence.rb, index.html.erb, left_over_payments_controller.rb, requirements.md, staff-handbook.md, unpaid_lessons_test.rb, urgent_class.rb |
| #1159 | `8eeec4d88` | place_lost.rb, urgent_class.rb, words.rb |
| #1165 | `d3130facc` | README.md, cancel_by_student.rb, change.rb, change_lesson.rb, close.rb, edit_details.rb, join.rb, notification.rb, notification_test.rb, set.rb, switched_off.rb, words_test.rb |
| #1170 | `491560473` | requirements.md |
| #1173 | `52a1fcc93` | none |
| #1197 | `ebb7ec9cf` | place_hold.rb |
| #1198 | `8e6d01893` | README.md |
| #1199 | `b938012e2` | README.md, cutover.md |
| #1201 | `0e717392b` | password_reset.rb, requirements.md |
| #1216 | `e1266c776` | README.md, lesson_link_pages_test.rb |
| #1217 | `93022d3d2` | coach_removals.rb, pay_back.rb |
| #1237 | `7e1a48c2d` | lesson_page.rb, lessons.rb |
| #1257 | `e8b43a132` | README.md |
| #1258 | `bcd0a6b7f` | the list only |
| #1270 | `2d22d35a5` | apple_calendar_widgets.dart |
| #1292 | `fea5600d9` | README.md, booking_page.rb |
| #1303 | `ed12e7d51` | index.html.erb, requirements.md, settle.rb |
| #1318 | `5a444f724` | README.md, card_holds_job.rb, lesson_page.rb, requirements.md |
| #1319 | `22f41fbe8` | card_payment.rb, requirements.md |
| #1320 | `c1aa76d06` | chargeback.rb, disputes_controller.rb, staff-handbook.md, students.rb |
| #1334 | `cc5a7381a` | joshua-steps.md |
| #1336 | `5cb077020` | none |
| #1337 | `e99baf2df` | close_account.rb, close_account_test.rb, requirements.md |
| #1354 | `df785d2f1` | none |
| #1356 | `0f3004f44` | taken_early.rb |
| #1362 | `4f933d1ae` | none |
| #1391 | `ea36970c8` | none |
| #1392 | `09b9c5d66` | none |
| #1429 | `0b4b9b634` | none |
| #1430 | `f8194afdc` | README.md |
| #1442 | `9bb20b322` | answer_lost_hold.rb, hold_failed.rb, place_lost.rb, requirements.md, words.rb |
| #1488 | `3db39f7de` | package_link_buy_test.rb, page.rb, renew_test.rb, requirements.md, student_package_link.json, student_package_link_test.dart |
| #1527 | `8c644a093` | none |
| #1528 | `68a9f10f7` | none |
| #1529 | `18f87bc5f` | none |
| #1530 | `5ade0610c` | none |
| #1534 | `fe77d89fb` | pay_back.rb |
| #1536 | `9a5abeb63` | none |
| #1537 | `07bcd7390` | none |
| #1538 | `a224727cc` | staff-handbook.md |
| #1539 | `65e3f9ef9` | none |
| #1540 | `a99aa24b0` | none |
| #1544 | `e1fb78cfa` | none |
| #1546 | `89f651b9c` | disputes_controller.rb, index.html.erb, requirements.md, unpaid_lessons_controller.rb, urgent_class.rb |
| #1547 | `cd491505a` | none |
| #1550 | `9e15e0e0f` | none |
| #1553 | `aeb2b1a54` | none |
| #1554 | `5bc930e07` | none |
| #1555 | `c18e2a9a6` | chargeback.rb, disputes_controller.rb, staff-handbook.md, students.rb |
| #1558 | `e54c9c9a6` | none |
| #1559 | `7bef34b86` | staff-handbook.md |
| #1560 | `c737fb1eb` | none |
| #1561 | `7c1832f07` | none |
| #1565 | `692b6c3b4` | none |
| #1566 | `ef9d73aeb` | README.md, staff-handbook.md |
| #1568 | `d1edc4570` | none |
| #1571 | `b9ea8d632` | requirements.md |
| #1572 | `cd64d6216` | none |
| #1573 | `26fd987a8` | none |
| #1575 | `edbf450af` | none |
| #1579 | `ef312f197` | none |
| #1583 | `69ba0a69b` | live.md |
| #1584 | `715db2fc1` | none |
| #1585 | `8ca8bee3a` | none |
| #1588 | `ac1235ed6` | staff-handbook.md |
| #1590 | `a8fa95d2c` | none |
| #1592 | `bbc36b522` | none |
| #1595 | `190cbe123` | none |
| #1596 | `8c5ad850e` | none |
| #1609 | `18a063e9d` | none |
| #1613 | `6fb5d1a54` | none |
| #1623 | `942cfaff2` | none |
| #1624 | `df682e15a` | none |
| #1625 | `45e721377` | none |
| #1632 | `64b908984` | none |

In main or closed since the lists above were made, so leave them out of the orders and conflicts: #1051, #1112, #1116, #1145, #1167, #1171, #1176, #1196, #1208, #1212, #1220, #1221, #1225, #1226, #1243, #1267, #1268, #1269, #1272, #1276, #1285, #1295, #1296, #1297, #1298, #1300, #1301, #1305, #1306, #1307, #1310, #1311, #1312, #1325, #1331, #1339, #1346, #1348, #1349, #1350, #1351, #1353, #1355, #1357, #1359, #1360, #1364, #1365, #1368, #1369.

## Session 7, 19:19 UTC: how the money ones go in, tried as squashes on f58d7f94a (6,589 tests, 0 failures)
- #1108 first: nothing to do by hand.
- #1180: GitHub says clean, and it is NOT. taken_early_test.rb gets the test "a class that ended for less than the bank's screen asked..." twice and the whole suite won't start. After #1108: take main into #1180, delete one copy, push, wait for green, then merge.
- #1109, then #1099: nothing.
- #1277 after #1109, four files. disputes_job.rb and disputes_job_test.rb: #1277's whole. recurring.yml: keep main's report_alert. requirements.md: keep main's lesson-link block and #1277's "Chargebacks in the app" line.
- #1318 waits for his yes too (its own text says so).
