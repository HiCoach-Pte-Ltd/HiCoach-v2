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
| #1571 | #1554 | `docs/requirements.md` point 14 | ours, with #1571's email in place of "No notice, email or push is sent" |

**What git doesn't show:**
1. **#1554 with #1336: somebody HiCoach switched off could start again.** #1336 closes such an account after 3 years, and #1554 lets a closed account's email start a new one. #1554's own words say no. `Access.found` also takes `User.where.not(switched_off_at: nil)`. Test in `sessions_test.rb`. Whichever goes in second carries it.
2. **#1571 with #1596: a security email is lost.** Both name the mailer's question differently. `ClosedMailer` must say `def to_shut_account? = false`; with #1571's own name the "You didn't ask for this?" email to the old address is never sent.
3. #1571 with #1554: `ClosedSignIn.tell` sends nothing when `Access.by_email` finds an account; its email says that they can start again. Test in `closed_sign_in_test.rb`.
4. Tests that meet another answer: #959's tick (`adult: true`) in #1554's and #1596's tests (`sessions_test.rb`, both `account_closure_test.rb` of the API, the web one, `closed_accounts_test.rb`, `old_accounts_test.rb`); `password_resets_test.rb` (the closed one gets #1571's email); `student/close_account_test.rb` (`last(4)`, and `AdultNeeded` in place of "closed").

Checked: 3,055 related tests, 0 failures. Left out: #1270.
