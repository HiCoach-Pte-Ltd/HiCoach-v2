# For the stores' reviewers (draft, 23 Dec 2026)

Apple asks for a working sign-in and for every new feature to be named: "generic descriptions will be rejected"
([guidelines 2.1 and 2.3.1](https://developer.apple.com/app-store/review/guidelines/), read 23 Dec 2026).

Before you paste:

- The two sign-ins are made on the live server (`joshua-steps.md`, section O, step 3) and it stays on during the review.
- **Never write the passwords in this repository or in a chat.** Type them straight into the store's page, where the
  notes say `[the coach's password]`.
- The words "a filter stops offensive words" are true only once your list is on the live server (`docs/deploy/live.md`,
  `live-blocked-words`). Without it, Apple can refuse the app under 1.2: do that first.
- Open both sign-ins on your phone once and follow the notes yourself. On 23 Dec 2026 Claude followed them in a browser, on its own machine:
  both sign-ins, booking as far as the card, the screens for moving and cancelling, reporting and blocking in a chat, answering a request,
  the wallet, and making and closing a new account with a stand-in for Apple's sign-in. On 24 Dec 2026 Claude followed
  every step again, in order, on a fresh database at phone size, with an American WhatsApp number: also a booking to the end without a card,
  holidays as far as the list of lessons, reporting a review, and making both sign-ins new again. The one screen that stops a reviewer
  abroad is the card. Not tried: a real phone or tablet, adding a card, and connecting a calendar (on Android its row shows only once the Google
  Calendar keys are on the live server).
- The WhatsApp numbers in the samples are made up, so "Send a photo or video on WhatsApp" in a chat opens WhatsApp with nobody there.
- **Don't put a card on the two sign-ins, yours least of all.** The stores' reviewers have the passwords, and could buy a S$750 package with
  it. The command that makes them new again also stops while a card is on one. The notes show a booking to the end without a card.
- The sample lessons and requests last about a month after the command was run. Run it again before each time you send the app in.
- **A reviewer abroad can't add a card**, because only cards issued in Singapore are taken. The notes show how to book a lesson
  without one: the sample coach has sent two, one for each store, and credit pays. So no video has to go with the app. Only if Apple asks to see a
  card being charged, record your phone's screen while you add your own card, and attach the video to your answer.
- A new account asks for the age tick first (#959): in the "make a new account" steps below, add `tick "I'm 18 or over"` and
  `tap "Make my account"` right after `tap "Continue with Apple"`.

## Apple: App Review Information

| Field | Paste |
| --- | --- |
| Sign-in required | Ticked |
| User name | `student@app-review.example` |
| Password | The student's, typed by you |
| Contact: first name, last name, phone, email | Yours. Apple calls or writes there if something is unclear |
| Attachment | None |

**Notes** (3,921 characters; the most is 4,000 from memory, not checked)

```text
HiCoach is for sports lessons in Singapore, given in person on a court. Version 2.0.0 is a full rebuild of the app.

TWO SIGN-INS (tap "Sign in with email")
Student: the user name and password above.
Coach: coach@app-review.example, password [the coach's password]
Both hold made-up people, lessons and phone numbers.

WHAT IS NEW IN 2.0.0
Student side:
- Home shows the next lesson and, further down, "Your coach". Tap Book there to see the coach's open times.
- Lessons: open a lesson to ask to move it or to cancel it. The cost of a late cancellation is shown first.
- Account, then Find a coach: by sport and area, with group classes. It can be empty until coaches join, as our sample coach isn't listed. Use "Your coach" on Home.
- Messages: a chat with the coach, with Book at the top.
- Account: card, children, holidays, calendar, notifications, help, terms and privacy policy.
Coach side (requests open first: answer one, or close them with the X):
- Schedule by day and week, with the requests.
- New lesson, on Home: a link for a lesson, a group class or a package.
- Settings: tap the round picture at the top left of Home. Packages, promo codes, weekly hours and the calendar are there.
- Holidays, under Schedule, with a list of the lessons they change before anything is set.
- Wallet, for earnings and withdrawals to a bank account. It is empty here: the lessons are paid with sample credit.
- Calendar: Apple Calendar or Google Calendar, only if the coach or the student connects it.

PAYMENTS
Every lesson, group class and package is coaching in person, on a court, outside the app (guideline 3.1.3(e)), so in-app purchase isn't used. Nothing is taught online and no digital content is sold. "Credit" is hours of lessons in person, already paid for, with one coach. Only cards issued in Singapore are taken, so a card from another country is refused: our rule, not a fault.

A BOOKING TO THE END, WITHOUT A CARD
Signed in as the student: Home, "Waiting for you", tap a lesson the coach has sent, then Accept. It is booked, paid with sample credit. They are in the chat too. A booking the student starts asks for a card, even when credit pays. As the coach: tap Accept on a request, and the student's lesson is booked.

WHY AN ACCOUNT AND A WHATSAPP NUMBER ARE NEEDED
Lessons, payments and messages belong to an account. Anyone can browse coaches without an account at hicoach.app/explore.
A lesson is a meeting between two people at a court. The WhatsApp number lets the coach and the student reach each other on the day. It is shown only to a coach and student who have a lesson, a lesson link or a chat together.

MESSAGES, REVIEWS AND PROFILES
A filter stops offensive words in chats, reviews and profiles. In a chat, the three dots at the top right open "Report this chat" and "Block". Unblock is in the same chat. "Report this coach" is at the foot of a coach's page (Home, Book), and each review has its own Report: as the student, rate the coach (Home); then as the coach, open Settings, Reviews. Our staff read the reports. Contact: hello@hicoach.app, also under Help and contact in the app.

CLOSING AN ACCOUNT
Student: Account, then "Close your account". Coach: Settings, then "Close your account" near the bottom. An account with lessons, credit or money still open can't close until they are used, cancelled or withdrawn, and the screen lists them. The two sample accounts have lessons open. To close one fully, make a new account: sign out, tap "Continue with Apple", give a WhatsApp number (any country, starting with + and its code), choose "I'm a student or parent", then Account, "Close your account", type CLOSE and tap "Close my account". It closes at once, and the same Apple Account can't open HiCoach again.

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
Tap "Sign in with email" and use this user name and password. Home shows the next lesson and, further down, "Your coach". No card is needed: this account already has lessons, and only cards issued in Singapore are taken. To book one: Home, "Waiting for you", tap a lesson from the coach, then Accept. Find a coach (under Account) can be empty; use "Your coach" on Home.
```

Instructions for the second:

```text
Tap "Sign in with email" and use this user name and password. This is a coach's account, with lesson requests to answer (accept one, or close them with the X), a schedule and a package on sale. Accepting one books a lesson paid with sample credit, so no card is needed. Settings: the round picture at the top left of Home. Android can ask about notifications and about showing requests over the lock screen: the app works without both.
```

**If Google asks about full-screen notices** (section G of `joshua-steps.md`):

```text
HiCoach shows a full-screen notice for one thing: a new lesson request for a coach, so it is not missed. HiCoach is not a calling or alarm-clock app. The coach chooses whether to allow it, and gets a normal notification if it is off.
```
