# For the stores' reviewers (draft, 23 Dec 2026)

Apple asks for a working sign-in and for every new feature to be named: "generic descriptions will be rejected"
([guidelines 2.1 and 2.3.1](https://developer.apple.com/app-store/review/guidelines/), read 23 Dec 2026).

Before you paste:

- The two sign-ins are made on the live server (`joshua-steps.md`, section O, step 3) and it stays on during the review.
- **Never write the passwords in this repository or in a chat.** Type them straight into the store's page, where the
  notes say `[the coach's password]`.
- The words "a filter stops offensive words" are true only once your list is on the live server (`docs/deploy/live.md`,
  `live-blocked-words`). Without it, Apple can refuse the app under 1.2: do that first.
- Open both sign-ins on your phone once and follow the notes yourself.

## Apple: App Review Information

| Field | Paste |
| --- | --- |
| Sign-in required | Ticked |
| User name | `student@app-review.example` |
| Password | The student's, typed by you |
| Contact: first name, last name, phone, email | Yours. Apple calls or writes there if something is unclear |
| Attachment | None |

**Notes** (2,916 characters; the most is 4,000 from memory, not checked)

```text
HiCoach is for sports lessons in Singapore, given in person on a court. Version 2.0.0 is a full rebuild of the app.

TWO SIGN-INS (tap "Sign in with email")
Student: the user name and password above.
Coach: coach@app-review.example, password [the coach's password]
Both hold made-up people and lessons.

WHAT IS NEW IN 2.0.0
Student side:
- Home shows the next lesson and "Your coach". Tap Book there to see the coach's open times.
- Lessons: open a lesson to ask to move it or to cancel it. The cost of a late cancellation is shown first.
- Find a coach: by sport and area, with group classes. Our sample coach is kept out of this public list, so it can be empty for you if no coach has joined the new version yet. Please use "Your coach" on Home.
- Messages: a chat with the coach.
- Account: card, children, holidays, calendar, notifications, help, terms and privacy policy.
Coach side:
- Schedule by day and week, with a lesson request waiting for an answer.
- Lesson links, packages, promo codes and weekly hours.
- Holidays, with a list of the lessons they change before anything is set.
- Wallet, with earnings and withdrawals to a bank account.
- Calendar: Apple Calendar or Google Calendar, only if the coach connects it.

PAYMENTS
Students pay by card for lessons that take place in person, outside the app (guideline 3.1.3(e)), so in-app purchase isn't used. This includes packages of hours and group classes, which are also taught in person. Booking a new lesson asks for a card first. You don't need one: the sample student already has lessons to open.

WHY AN ACCOUNT AND A WHATSAPP NUMBER ARE NEEDED
Everything in the app belongs to an account: lessons, payments and messages. Anyone can browse coaches without an account at hicoach.app/explore.
A lesson is a meeting between two people at a court. The WhatsApp number lets the coach and the student reach each other on the day, for example when one is late or it rains. It is shown only to a coach and student who have a lesson, a lesson link or a chat together, never on a public page.

MESSAGES, REVIEWS AND PROFILES
A filter stops offensive words in chats, reviews and profiles. In a chat, "Report or block" at the top reports the chat or blocks the person. A coach's page and each review have their own Report. Our staff read the reports. Contact: hello@hicoach.app, also under Help and contact in the app.

CLOSING AN ACCOUNT
Student: Account, then "Close your account". Coach: Settings, then "Close your account" under Account. An account with lessons, credit or money still open can't close until they are used, cancelled or withdrawn, and the screen lists them. The two sample accounts have lessons open. To close one fully, make a new account with Sign in with Apple.

PERMISSIONS
Notifications are asked for once, on Home. Calendar and photos are asked for only when a person uses a feature that needs them. The app works without all three.
```

## Google: App access

Play Console → HiCoach → **Policy → App content → App access** → "All or some functionality is restricted". Add two sets of
instructions. Names of fields are from memory: check on the page.

| Field | The first | The second |
| --- | --- | --- |
| Name | `Student` | `Coach` |
| User name | `student@app-review.example` | `coach@app-review.example` |
| Password | The student's, typed by you | The coach's, typed by you |

Instructions for the first:

```text
Tap "Sign in with email" and use this user name and password. Home shows the next lesson and "Your coach". No card is needed: this account already has lessons. Find a coach can be empty; use "Your coach" on Home.
```

Instructions for the second:

```text
Tap "Sign in with email" and use this user name and password. This is a coach's account, with a lesson request to answer, a schedule and a package on sale.
```

**If Google asks about full-screen notices** (section G of `joshua-steps.md`):

```text
HiCoach shows a full-screen notice for one thing: a new lesson request for a coach, so it is not missed. HiCoach is not a calling or alarm-clock app. The coach chooses whether to allow it, and gets a normal notification if it is off.
```
