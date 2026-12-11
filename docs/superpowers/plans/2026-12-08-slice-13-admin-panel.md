# Slice 13: the admin panel, plan

Written 8 Dec 2026. Spec: `docs/requirements.md`, "Admin panel sign-in" (with Joshua's 8 Dec details),
"Chat, 8 Dec 2026" (staff in a chat, not answering, report and block) and the roadmap's slice 13.

Joshua asked on 8 Dec 2026 to start the admin panel now, ahead of the order in the roadmap. It is built
from `main`, apart from the payments branches, and touches none of their files.

## Pieces

| Piece | What | State |
| --- | --- | --- |
| A | Staff sign-in with Google (@hicoach.app only, staff list only), the staff list, the chats: every chat, "not answering", reported, reading one (each opening logged), the log of openings, a "HiCoach" message | Merged (pull requests #93 and #98) |
| B | Sunday payouts: the list for Joshua to approve, then sent through Airwallex | Merged, 9 Dec 2026: the coach's bank account on the server (pull request #127) and the Payouts page with the sending (pull request #129). Only named staff approve payouts (pull request #134). The bank account screen in the coach app is built (its own pull request). Still to do: a try in Airwallex's test environment. Real payouts wait for Airwallex's written answer (open decision 13) |
| C | Coaches: verifying (the badge), removing a photo or video, penalty points, renaming and merging sports, moving a listing to another sport; and a reported chat marked as dealt with | Merged (pull request #111) |
| D | Disputes: the dispute log and contests | With slice 7's contests. The Disagreements page and "Leave it as it is" came with slice 7's piece 6d (11 Dec 2026); the decisions that move money came with its part 2 the same day |
| Unpaid | Settling an unpaid lesson: HiCoach pays the coach, or it is marked paid to HiCoach or to the coach (decided 9 Dec 2026); then a warning on every page when the hold check stops | Settling: merged (pull request #160; the "are you sure" fix is pull request #170). The warning: merged (pull request #163) |
| Students | The Students list (all, with unused credit, owes money; search by name, email or number) and one student's page: details, last seen, this year's cancellations and spending, children, coaches, credit, cards, what they owe, lessons and chats (decided 9 Dec 2026). Then three staff actions, each its own pull request: extend a credit's expiry, stop a student booking, change an upcoming lesson | The list and page: merged (pull request #174). Extending credit: merged (pull request #175). Stopping booking: pull request #176. Changing a lesson: merged (pull request #177) |
| E | Promo codes and banners; settings | With slice 11 |

## Piece A: how it works

- Address (Joshua, 8 Dec 2026): in production the panel opens at the root of `ADMIN_HOST`
  (`admin.hicoach.app`, then `admin.hicoach.app/chats`, `/staff` and so on), and answers on no other
  host. Without `ADMIN_HOST` (staging, development, tests) it sits under `/admin` on the backend's own
  address. The routes read `ADMIN_HOST` when the app starts.
- Sign-in: Google's button, asking for a hicoach.app account. The server checks Google's token
  (`Identity::GoogleToken`), that its Workspace domain (`hd`) is `STAFF_GOOGLE_DOMAIN` (default
  `hicoach.app`) and that the email is on the staff list and not removed. The login is the same
  `User` as everywhere else (`Identity::SocialLogin.google`) and gets the `admin` role. 2-step
  verification is enforced by Google Workspace, not checked here (Decided 8 Dec).
- Every page checks the staff list again, so a removed staff member is out at their next click.
- The first staff member: `bin/rails admin:add_staff EMAIL=joshua@hicoach.app`, run once per
  environment. After that, staff add each other in the panel.
- Staff list (`staff_members`): email, who added them and when, who removed them and when, last
  sign-in. Removing keeps the row, so the log of chat openings still names the person.
- Chat openings (`chat_openings`): staff member, chat, time. Written every time a chat page is opened,
  before the messages are shown.
- Chats: three lists ("Not answering" first, oldest wait at the top; "Reported", newest first; "All
  chats", newest message first, searchable by coach or student name or email). A chat page shows
  every message with who sent it; a staff message shows "HiCoach" and, to staff only, which staff
  member wrote it; any block and any reports are shown above the messages.
- A staff message goes through `Chat::Post` as "staff", so it never counts as the coach's reply and
  doesn't take the chat off "not answering" (spec, "HiCoach staff in a chat").
- Times are Singapore time. The pages follow `docs/brand.md` tokens and are laid out for a computer.

## Piece C: how it works (Joshua's answers, 9 Dec 2026)

- Verified badge: staff give it on their own judgement with a note of what they checked; staff take it
  away with a reason. `coach_profiles.verified_at` holds the badge; `coach_verifications` keeps every
  giving and taking away (who, when, note).
- Penalty points: staff add a point (reason `added_by_staff`, with a note, for no lesson) and remove
  any point with a reason; a removed point stays on record and no longer counts. The points that count
  now are those since the last gap of more than 14 days, and none once 14 days have passed since the
  last (`PenaltyPoint.count_now`). A coach with 5 or more is hidden from search and shows again as soon
  as they have fewer (`CoachProfile#hidden_from_search?`, for the search slice to use). This replaces
  "out of search for 1 month".
- Photo and video: staff remove either (`Coach::Media#remove!`); the file is deleted.
- Sports: rename (a name another sport has is refused, with a pointer to merging); merge one sport
  into another, moving coaches, lessons, series, classes and price changes, then the merged sport goes;
  move one coach's listing, with their lessons and the rest for that sport.
- Reported chats: "Mark as dealt with" records who and when; the Reported list shows the open ones,
  and "Dealt with" the rest.
- Staff sign-ins aren't cut off after a set time (Joshua didn't choose the 12-hour sign-out).

A coach who teaches both sports (Decided, Joshua, 9 Dec 2026): a merge waits while any coach teaches
both, since they have a rate for each. Staff are taken to a compare page that shows each such coach's
two listings side by side (rate, when added, lessons to come and done, students, weekly lessons
running, classes to come, a waiting price rise) and choose "Keep" on one. The other listing is removed
and what hangs on it moves to the kept sport (`Admin::Sports#keep_one!`); lessons and weekly lessons
already booked keep their price. Moving a coach's listing onto a sport they already teach leads to
the same page. When nobody teaches both, the page offers the merge.

## Piece B: the Sunday payouts (Joshua's answers, 9 Dec 2026)

- A coach gives a bank account in the coach app before the first withdrawal. It is kept with Airwallex
  only, as a payout recipient: HiCoach keeps Airwallex's recipient ID and the last 4 digits, never the
  full number, and the admin panel shows no more than that.
- Sending is automatic from the start: Joshua approves the Sunday list in the admin panel and the panel
  tells Airwallex to send every transfer. There is no stage where staff type transfers by hand, so no
  "mark as paid" tick.
- Order of work: the bank account (API, coach app screen, Airwallex recipient) belongs to slice 4's
  piece C and comes first; then the admin panel's list, approval and sending, with what came back from
  Airwallex for each transfer (sent, paid, failed and why).
- It can be built and tried with `Payments::Fake` and in Airwallex's test environment. Real payouts
  wait for Airwallex's written answer on its payout service and on what it needs from each coach
  (open decision 13).

Answered by Joshua, 9 Dec 2026:

- A failed payout (wrong account number, closed account) is held and sent again; the money never goes
  back into the wallet. One still held on the next Sunday goes with that Sunday's list.
- Staff can hold one coach's payout back with a typed reason and release it later; the rest is sent.
- The panel shows Airwallex's balance beside the list's total, blocks approval when the balance can't
  cover the list, and warns when paying would leave less than S$500 (changeable later).
- A coach gives a Singapore bank account only: bank from a list, account number, name on the account.

Built in this order, each its own pull request:

1. The coach's bank account on the server: `Payments` gateway methods `create_recipient` and
   `delete_recipient`, the `coach_bank_accounts` table (recipient ID, bank, last 4 digits),
   `GET` and `PUT /api/v1/coach/bank_account`, and no withdrawal without a bank account.
2. The Sunday list in the admin panel: holding back, approving, sending each transfer, what Airwallex
   says came of each, sending a failed one again, and the balance check.
3. The bank account screen in the coach app (built 9 Dec 2026): `mobile/lib/features/payments/`
   `bank_account_screen.dart`, opened from the Wallet tab and from Settings; Joshua's answers are
   in `docs/requirements.md`, "In the coach app".

How piece 2 is built:

- Tables: `payouts` (one row for each transfer asked of Airwallex: the withdrawal, who approved it,
  the amount, the recipient and bank it went to, its own `request_id`, Airwallex's transfer ID and
  status, the failure reason) and three columns on `withdrawals` for a hold (`held_at`,
  `held_reason`, `held_by_id`). A withdrawal is `requested`, `sending`, `paid` or `failed`.
- Services in `backend/app/services/payouts/`: `List` (the page), `Hold`, `Approve` (makes the
  payouts, checks the balance and that the list hasn't changed), `Send` (asks Airwallex for a
  transfer with this `request_id` first, then makes it), `Sync` (asks where a transfer stands) and
  `Outcome` (records it on the payout and the withdrawal, tells the coach).
- Jobs: `SendPayoutJob` for each approved payout; `PayoutsJob` every 5 minutes for payouts that
  haven't reached Airwallex, those on their way, and those paid in the last 3 days.
- Airwallex's `payout.transfer.*` messages go to `Payouts::Sync`.
- Who approves: `staff_members.approves_payouts`. `Payouts::Approve` refuses anyone else, and
  `Admin::StaffList#approves_payouts!` lets only someone who has it give it or take it away. The
  first one: `bin/rails admin:payout_approver EMAIL=joshua@hicoach.app`, run once per environment
  (it also puts the email on the staff list). This command goes into the setup guide with the rest
  of the admin panel's setup.
- `Payments` gateway methods `send_payout`, `payout`, `find_payout` and `balance_cents`, in
  `Payments::Airwallex` and `Payments::Fake`.

To check in Airwallex's test environment before the first real payout (this PC and the tests use
`Payments::Fake`):

- That a person's Singapore account is accepted with the fields sent (the name on the account is
  also sent split into a first and a last name, which Airwallex asks for from a person).
- That a transfer is accepted with the reason sent (`professional_business_services`) and the
  reference "HiCoach payout", and that asking for a transfer by its `request_id` finds it.
- That the balance read is the Singapore dollar amount the Airwallex web app shows as available.
- That the `payout.transfer.*` messages arrive: the message subscription needs the transfer events
  ticked (`docs/deploy/staging.md`, step 9).
- Whether the Airwallex account asks a second person to approve each transfer; the page then says
  "Waiting for approval in Airwallex".
The payout calls name the version of Airwallex's API they are written for (2025-06-30), because the
addresses changed between versions.

## Questions for Joshua (Recommended until he answers)

1. Answered 9 Dec 2026: reported chats get "Mark as dealt with".
2. Answered 9 Dec 2026: no set time; a staff sign-in lasts as long as the browser keeps its cookie.
3. Answered 11 Dec 2026 (yes to the built rule): whether staff may remove themselves. Built: nobody can remove themselves, so the list can't end up
   empty.
4. Answered 9 Dec 2026: only named people approve and send the Sunday payouts; someone who already
   does names the others on the Staff page; other staff see the page and can hold back or release.

## Checks

Integration tests in `backend/test/integration/admin/` and model tests for the two new tables. The
backend's tests run on GitHub Actions on the pull request (this PC can't run them).
