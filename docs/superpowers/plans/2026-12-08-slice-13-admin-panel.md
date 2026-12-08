# Slice 13: the admin panel, plan

Written 8 Dec 2026. Spec: `docs/requirements.md`, "Admin panel sign-in" (with Joshua's 8 Dec details),
"Chat, 8 Dec 2026" (staff in a chat, not answering, report and block) and the roadmap's slice 13.

Joshua asked on 8 Dec 2026 to start the admin panel now, ahead of the order in the roadmap. It is built
from `main`, apart from the payments branches, and touches none of their files.

## Pieces

| Piece | What | State |
| --- | --- | --- |
| A | Staff sign-in with Google (@hicoach.app only, staff list only), the staff list, the chats: every chat, "not answering", reported, reading one (each opening logged), the log of openings, a "HiCoach" message | Merged (pull request #93); opening at the root of admin.hicoach.app follows in its own pull request |
| B | Sunday payouts: the list for Joshua to approve, then sent through Airwallex | After slice 4's wallet and withdrawals are merged |
| C | Coaches: verifying (the badge), removing a photo or video, penalty points, renaming and merging sports, moving a listing to another sport | Questions first |
| D | Disputes: the dispute log and contests | With slice 7's contests |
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

## Questions for Joshua (Recommended until he answers)

1. Reported chats have no "dealt with" mark yet: the list only grows. Recommended: a "Mark as dealt
   with" button that records who and when, and moves the report to a "Dealt with" list.
2. How long a staff sign-in lasts. Recommended: signed out after 12 hours, or when the browser is
   closed. Not built until decided; today the sign-in lasts as long as the browser keeps its cookie.
3. Whether staff may remove themselves. Built: nobody can remove themselves, so the list can't end up
   empty.

## Checks

Integration tests in `backend/test/integration/admin/` and model tests for the two new tables. The
backend's tests run on GitHub Actions on the pull request (this PC can't run them).
