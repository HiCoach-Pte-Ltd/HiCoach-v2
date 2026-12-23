# Telling people about the move, a week ahead

Drafts for Joshua to read, change and send himself. The spec asks for this: the cutover night is "announced a week
ahead" ("Cutover plan" in `docs/requirements.md`). Nothing in HiCoach sends these messages. The order of the whole
night is `cutover.md`.

Each draft says only what the plan says today. None of them makes a promise about fees, refunds or privacy.

## Fill in first

| Blank | What goes there | For example |
|---|---|---|
| `[NIGHT]` | The night of the move, with the weekday | Tuesday night, 12 January |
| `[OFF FROM]` and `[BACK AT]` | When the old app stops and the new one opens, Singapore time. The plan suggests 1 am to 5 am | 1 am and 5 am on Wednesday 13 January |

Check these on the day you send. The drafts are wrong if one of them has changed:

- **Cards.** Each student gets one of two versions, "The card moved" or "The card didn't move" (the table below). For the
  coaches, keep one of the two lines marked CARDS.
- **Photos and videos.** Keep one of the two lines marked PHOTOS in the coaches' drafts. Keep "moved" only after the
  photos have been copied, or when a dry run says they will be (`cutover.md`, "The night, in order").
- **Old phones.** The drafts say which phones can't take the new app, and send those coaches to coach.hicoach.app. Keep one of the two
  lines marked BROWSER in the coaches' drafts. Keep "with Google and Apple" only if all three of these are true, because a coach reads it
  a week early but uses the page after the move, when it runs on the live server:
  1. Open `https://coach.hicoach.app` on a computer, signed out. **Continue with Google** and **Continue with Apple** both show, and each
     one signs you in when you press it (`joshua-steps.md`, "Google and Apple in the browser version of the coach app", step 10).
     Until the night this page is the test site.
  2. `https://coach.hicoach.app` is in the live server's Google client, and `https://coach.hicoach.app/` in Apple's Services ID
     (`live.md`, step 3).
  3. `LIVE_GOOGLE_WEB_CLIENT_ID` and `LIVE_APPLE_WEB_CLIENT_ID` are filled in at GitHub (`live.md`, step 4).

  Only one of the two buttons works, or you aren't sure? Keep "without". It is safe for everyone.
- **Weekly lessons the import sets aside.** A few don't move, and `cutover.md` ("Before the night", item 6) lists them.
  Write to those coaches yourself, with the name and time of each lesson.
- **Credit that stays behind.** A few students have credit that doesn't move, for example with a coach who closed their
  account (`cutover.md`, "Before the night"). The drafts say credit moves by itself, which isn't true for them. Write to each
  of them yourself.

**Which version a student or parent gets**

| Their card in the old app | Version |
|---|---|
| In Airwallex's list with no failure reason, verified, and issued in Singapore | The card moved |
| In the list, but not all of that. Or not in the list | The card didn't move |
| They never saved one | The card didn't move, without the sentence "Your saved card couldn't be moved." |
| You aren't sure | The card didn't move. If it did move, they see it already there |

Airwallex's list hasn't come back by the day you send? Then everyone gets "The card didn't move". How to find the people in
the list is in `joshua-steps.md`, Q.

## Who sends it, to whom and how

- **When:** a week before `[NIGHT]`, in the daytime. If the night has to be tried again, send a short note with the new
  date.
- **Who:** Joshua, from hello@hicoach.app and from HiCoach's WhatsApp, +65 9737 5966.
- **To whom:** every coach, student and parent with a confirmed, open account in v1. The email addresses and numbers are
  there. Don't copy the list into this repo. Someone who is both a coach and a student gets both messages.
- **Email:** one email for each person, or a tool that sends them one by one. Never put everybody in "To" or "Cc",
  because each of them would see the others' addresses.
- **WhatsApp:** message people one by one, or use a broadcast list. A broadcast only reaches people who have saved
  HiCoach's number, so the email is the one that counts. Don't make a group: everyone in it sees everyone's number.

## Coaches: email

Where a line starts with *CARDS*, *PHOTOS* or *BROWSER*, keep the one that is true, delete the other, and delete the words in italics.
The WhatsApp draft has the same pairs.

**Subject:** HiCoach is moving to a new app on `[NIGHT]`

> Hi `[NAME]`,
>
> On `[NIGHT]` we're moving HiCoach to a new app. It replaces the one on your phone.
>
> **When HiCoach is off**
> From `[OFF FROM]` to `[BACK AT]`, nobody can open HiCoach or book. Your booked lessons stay booked.
>
> **What moves by itself**
> - Your account. Sign in as you do now, with the same email and password, or with Google or
>   Apple. The first time, we may email you a code to check it's you.
> - Your booked lessons and weekly lessons.
> - Your students, and the lesson credit they have left with you. Lessons on credit from the old app add nothing to your new Wallet.
> - Your hours, rate, packages and reviews.
> - Your chats from the last 2 years, without photos or files.
> - *PHOTOS, moved:* Your profile photo and your intro video.
>
> **What you need to do after the move**
> 1. Update HiCoach from the App Store or Google Play.
> 2. Sign in, and check your lessons for the next 4 weeks.
> 3. Add your bank account in Wallet. You need it before your first withdrawal in the new app.
> 4. Add your WhatsApp number when the app asks for it.
> 5. *PHOTOS, not moved:* Add your photo and video again.
>
> Lessons that end before the move are paid out the way they are now.
>
> *CARDS, moved:* Your students get their own message. Most of their saved cards move too. We tell the few whose card didn't.
>
> *CARDS, not moved:* Your students get their own message. They need to add their card again, so it helps if you remind them.
>
> **If your phone is old or full**
> The new app needs Android 7 or iOS 15, or newer. If your phone says it has too little space, free about 1 GB and
> try again.
>
> *BROWSER, with Google and Apple:* If it still can't update, open coach.hicoach.app on a newer phone or a computer, and sign in as
> you do now.
>
> *BROWSER, without:* If it still can't update, open coach.hicoach.app on a newer phone or a computer. You need an email and a password
> there. If you sign in with Google or Apple, write to hello@hicoach.app first.
>
> If something is missing or looks wrong, write to hello@hicoach.app or WhatsApp us at 9737 5966.
>
> Joshua
> HiCoach

## Coaches: WhatsApp

> Hi `[NAME]`, it's Joshua from HiCoach. On `[NIGHT]` we're moving to a new HiCoach app.
>
> HiCoach is off from `[OFF FROM]` to `[BACK AT]`. Booked lessons stay booked.
>
> *PHOTOS, moved:* Your lessons, students, their credit, your hours, rate, packages, reviews, chats, photo and video move by themselves.
>
> *PHOTOS, not moved:* Your lessons, students, their credit, your hours, rate, packages, reviews and chats move by themselves.
>
> Lessons on credit from the old app add nothing to your new Wallet.
>
> After the move, please:
> 1. Update the app and sign in as you do now.
> 2. Check your lessons for the next 4 weeks.
> 3. Add your bank account in Wallet, before your first withdrawal.
> 4. Add your WhatsApp number when the app asks for it.
> 5. *PHOTOS, not moved:* Add your photo and video again.
>
> *CARDS, moved:* Most of your students' cards move too, and we tell the few whose card didn't.
>
> *CARDS, not moved:* Your students need to add their card again, so please remind them.
>
> The new app needs Android 7 or iOS 15, or newer. If your phone says it has too little space, free about 1 GB and try again.
>
> *BROWSER, with Google and Apple:* If it still can't update, open coach.hicoach.app on a newer phone or a computer, and sign in as you do now.
>
> *BROWSER, without:* If it still can't update, use coach.hicoach.app on a newer phone or a computer. If you sign in with Google or Apple, tell me first.
>
> If anything looks wrong, reply here or write to hello@hicoach.app.

## Students and parents: email, the card moved

**Subject:** HiCoach is moving on `[NIGHT]`

> Hi `[NAME]`,
>
> On `[NIGHT]` we're moving HiCoach to a new app. It replaces the one on your phone.
>
> **When HiCoach is off**
> From `[OFF FROM]` to `[BACK AT]`, nobody can open HiCoach or book. Your booked lessons stay booked.
>
> **What moves by itself**
> - Your account. Sign in as you do now, with the same email and password, or with Google or
>   Apple. The first time, we may email you a code to check it's you.
> - Your booked lessons and weekly lessons.
> - Your saved card. You don't need to add it again. Your bank may still ask you to approve a payment.
> - The lesson credit you have left with each coach, and the date it lasts until.
> - Your reviews, and your chats from the last 2 years, without photos or files.
>
> **What you need to do after the move**
> 1. Update HiCoach from the App Store or Google Play.
> 2. Sign in, and check your lessons for the next 4 weeks.
>
> **If your phone is old or full**
> The new app needs Android 7 or iOS 15, or newer. If your phone says it has too little space, free about 1 GB and
> try again. If it still can't update, open hicoach.app in its browser and sign in there.
>
> If something is missing or looks wrong, write to hello@hicoach.app or WhatsApp us at 9737 5966.
>
> Joshua
> HiCoach

## Students and parents: email, the card didn't move

**Subject:** HiCoach is moving on `[NIGHT]`: please add your card again

> Hi `[NAME]`,
>
> On `[NIGHT]` we're moving HiCoach to a new app. It replaces the one on your phone.
>
> **When HiCoach is off**
> From `[OFF FROM]` to `[BACK AT]`, nobody can open HiCoach or book. Your booked lessons stay booked.
>
> **What moves by itself**
> - Your account. Sign in as you do now, with the same email and password, or with Google or
>   Apple. The first time, we may email you a code to check it's you.
> - Your booked lessons and weekly lessons.
> - The lesson credit you have left with each coach, and the date it lasts until.
> - Your reviews, and your chats from the last 2 years, without photos or files.
>
> **What you need to do after the move**
> 1. Update HiCoach from the App Store or Google Play.
> 2. Sign in, open Account, then Your card, and add your card. Your saved card couldn't be moved.
>
> Please add your card on the first day. A lesson that is paid by card needs one at least 24 hours before it starts, or
> earlier if your coach's free cancellation ends sooner. Without a card by then, the lesson is cancelled. A lesson in the
> first 24 hours after the move isn't cancelled. If it is paid by card, we'll ask you to add your card for it at once.
>
> **If your phone is old or full**
> The new app needs Android 7 or iOS 15, or newer. If your phone says it has too little space, free about 1 GB and
> try again. If it still can't update, open hicoach.app in its browser and sign in there.
>
> If something is missing or looks wrong, write to hello@hicoach.app or WhatsApp us at 9737 5966.
>
> Joshua
> HiCoach

## Students and parents: WhatsApp, the card moved

> Hi `[NAME]`, it's Joshua from HiCoach. On `[NIGHT]` we're moving to a new HiCoach app.
>
> HiCoach is off from `[OFF FROM]` to `[BACK AT]`. Booked lessons stay booked.
>
> Your lessons, credit, chats, reviews and saved card move by themselves. You don't need to add your card again, but your bank may still ask you to approve a payment.
>
> After the move, please:
> 1. Update the app and sign in as you do now.
> 2. Check your lessons for the next 4 weeks.
>
> The new app needs Android 7 or iOS 15, or newer. If your phone says it has too little space, free about 1 GB and try again. If it still can't update, open hicoach.app in its browser.
>
> If anything looks wrong, reply here or write to hello@hicoach.app.

## Students and parents: WhatsApp, the card didn't move

> Hi `[NAME]`, it's Joshua from HiCoach. On `[NIGHT]` we're moving to a new HiCoach app.
>
> HiCoach is off from `[OFF FROM]` to `[BACK AT]`. Booked lessons stay booked.
>
> Your lessons, credit, chats and reviews move by themselves. Your saved card couldn't be moved.
>
> After the move, please:
> 1. Update the app and sign in as you do now.
> 2. Open Account, then Your card, and add your card on the first day. A lesson paid by card needs it at least 24 hours before it starts, or earlier with some coaches.
>
> The new app needs Android 7 or iOS 15, or newer. If your phone says it has too little space, free about 1 GB and try again. If it still can't update, open hicoach.app in its browser.
>
> If anything looks wrong, reply here or write to hello@hicoach.app.
