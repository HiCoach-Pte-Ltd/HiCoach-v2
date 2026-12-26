# The hour with two phones

For Joshua: one person, with an iPhone and an Android phone. No try on a real phone is written down yet, and Claude has no phone. The tries that would cost most if they
fail come first, so you can stop anywhere.

**It is for build 28 (2.0.0), the one that waits for you.** You need no new build. Build 28 is the app as it was on 24 Dec at 9:00 am, about 150 changes to the app behind the newest. Where
that matters, this page says so, and ["Mended already"](#mended-already-but-build-28-still-shows-it) lists what you needn't report. It works for a later build too.

**Before the hour**

- [ ] Do it between 8 am and 10 pm. At night a request comes without the alarm, on purpose.
- [ ] Both phones have **the old** HiCoach, from the App Store or Google Play. The test app comes over it, in try 1.
- [ ] Ready on a computer: [joshua-steps.md, A](joshua-steps.md#a-a-test-build-on-your-phones-about-an-hour), steps 4 and 5, up to "Install". Do steps 4.1 to 4.3 and 5.1 to 5.3 before the hour, because Apple and Google can make you wait.
- [ ] Ready on paper: the sample people's password (A, "Before you start", says where it is).

The two people are **Daniel**, the coach (`daniel@example.sg`), and **Lisa**, a parent (`lisa.moh@example.sg`). They share that password. All of it is on the test site: made-up people, no real money. Never type
a real card, and don't press Apple Pay or Google Pay, because those use your own.
Daniel is on holiday until Sun 27 Dec 2026, so his first free time is on Mon 28 Dec. That is right, not a fault. After "Reload the sample week" he is away on other days.

**What to send Claude:** the number of the try, "good" or what you saw instead, which phone, and a picture. "Good" helps too.
**Stop and write at once** if the app closes by itself, or says "Can't reach HiCoach right now" again and again. Once is fine: the test site sleeps when nobody uses it, and
needs half a minute to wake up.

## The hour

- [ ] **1. The new app lands on the old one** (15 minutes, both phones). Wrong here, everybody who updates on the night is stuck.
  Follow "The try over the old app" in [A](joshua-steps.md#a-a-test-build-on-your-phones-about-an-hour), its steps 1 to 5, and come back here at the sign-in page.
  - Good: the green icon stands where the old one stood, and the app opens on "Sign in or create an account".
- [ ] **2. Google and Apple let you in** (5 minutes). Press **Continue with Google** on the Android phone and **Continue with Apple** on the iPhone, with your own accounts.
  - Good: the app asks for your name, for a WhatsApp number, or how you will use HiCoach, or it opens a Home. All four mean that you are in. Any other sentence: send it.
    If Android asks "Show requests over the lock screen" here already, press **Open settings** and allow it.
  - Sign out again: **Sign out** is at the bottom of each of these pages. From a Home, use **Account**, or a coach's photo at the top, then the bottom of the page.
  - Now press **Sign in with email**: **Daniel on the iPhone, Lisa on the Android phone.** If it asks for a WhatsApp number, type your own (B's reload, in joshua-steps.md, takes it away again). If "Turn on notifications" comes, press **Continue** and **Allow**.
    Swipe the app away and open it again. Good: you are still signed in.
    If you said no to notices before, allow them for HiCoach in the phone's own Settings, or tries 3 to 5 can't work.
- [ ] **3. A request reaches a locked iPhone** (5 minutes). Swipe HiCoach away on the iPhone and lock it, sound on. On Android, as Lisa: **Book** beside Daniel, a free time at least two days from
  now, **Next**, **Book now**, **Just this lesson**. If it asks for a card first: `4035 5010 0000 0008`, any later date, any 3 digits.
  - Good: within a minute, "Booking request" with a sound. Tap it: the request itself opens, not only Home. Press **Accept**. Lisa's phone gets "Chloe's lesson is booked", and a tap on it opens that lesson.
- [ ] **4. A press on a screen that is out of date** (3 minutes). Leave Lisa's phone open on that lesson. On the iPhone, as Daniel, open the same lesson in **Schedule**: **Cancel**, then **Cancel lesson**.
  - Good: Lisa's phone is told "Chloe's lesson on ... is cancelled", and the lesson says so by itself. If it still offers **Move lesson**, press it: "This lesson is already cancelled."
  - Bad: the page stays as it was and lets Lisa move the lesson.
- [ ] **5. The alarm on a locked Android phone, on silent** (6 minutes). Sign out on both phones and swap: **Daniel on Android, Lisa on the iPhone.** If Android asks "Show requests over the lock screen", press
  **Open settings** and allow it. It asks only once: if you missed it, use Daniel's photo, **Notifications**, **Open settings**. Go back to HiCoach, swipe it away, put the phone on silent and lock it. As Lisa on the iPhone, book another time as in try 3.
  - Good: the Android screen lights up with the request over the lock screen, without a sound.
  - Close it without answering: "Unlock your phone to use HiCoach." In build 28 these words have two yellow lines under them. That is mended for the next build.
- [ ] **6. A card, and the bank's page inside the app** (5 minutes). As Lisa on the iPhone: **Account**, **Your card**, **Use a different card** (or **Add a card**).
  - First close the form halfway. Good: nothing is saved. Tell Claude which amount the form shows, and whether it has a "save this card" box.
  - Then `4012 0003 0000 0088`, any later date, any 3 digits. The bank's page asks for a code: `1234`. Good: you come back to HiCoach by yourself, and the card is there. Nothing is taken.
- [ ] **7. A package, and the same one again** (4 minutes). As Lisa: **Home**, **Book** beside Daniel, **Buy a package**, **See package**, **Pay S$750**. It is test money. If the bank's page comes, the code is `1234` again.
  Leave **Renew automatically** as it is. Under it stands "Packages don't renew automatically at the moment. This one won't, ticked or not." That is right: renewing is off, and the next build leaves the box out.
  - Good: "Your package is bought". Daniel's phone gets "Package bought".
  - Now do the same once more. Good with build 28: at the top, "You just bought this package, at ..., and you have ... of it left. Are you sure you want to buy another? Nothing has been taken." Build 28 can't answer that, so a second one can't
    be bought. The next build asks it in a pop-up, with **Buy another for S$750** and **Not now**. Bad: it buys a second one without asking.
- [ ] **8. A HiCoach link opens the app** (2 minutes). Send yourself `https://hicoach.app/daniel-reyes` in WhatsApp and tap it on the iPhone. Don't type it in the browser: that never opens an app.
  - Good: Daniel's booking page, inside the app. Tap it on the Android phone too: the app opens on Daniel's own Home, because the page is his. Android 11 or older opens the browser, on purpose.
- [ ] **9. Apple Calendar blocks a coach's hours** (5 minutes). Swap back: **Daniel on the iPhone, Lisa on Android.** As Daniel: his photo at the top of Home, **Calendar**, **Use Apple Calendar**. If it asks whether to use it
  instead, press **Use Apple Calendar** again. Allow full access.
  - Good: the iPhone's own Calendar app has a calendar called HiCoach, with his coming lessons.
  - Pick a day and an hour that Lisa's phone shows as free (**Book** beside Daniel). In the iPhone's Calendar, put an event of your own there, in another calendar. Open HiCoach on the iPhone and wait a minute. Open Daniel's page as Lisa again. Good: that hour is no longer free.

That is 50 minutes, and 10 for what goes slowly. "Too many tries with this email" means more than 10 sign-ins in 15 minutes: wait, it goes by itself.

## Mended already, but build 28 still shows it

No need to report these. The next build has the repair.

- The yellow lines of try 5. The same lines stand under "Last updated ..." when Lisa's phone has no signal.
- After you swap people on a phone, notices of the person who signed out are still in the phone's list. Swipe them away.
- On Android 14 and later with large text, a word like "Decline" can break in two. With a request on the screen, a swipe back turns the page behind it.
- From Android 15, the phone's own three buttons are white on a light bar.
- Under **Account**, Lisa has no **Payments**, no **Your name** and no **Sign out on all phones**.

## The next build (2.0.1): what is new and only a phone can show

Compared on 26 Dec 2026: build 28 (`0792a3d`) and the app of that day. What could do most harm comes first. **Don't delete the app before the first one.** These are N1 to N15: send Claude the number with its N. "Try 3" without an N is one of "The hour" above.
What is new and looks the same in a browser isn't here: Claude can press that itself.

- [ ] **N1. Update over build 28** (both phones), signed in as Daniel or Lisa. Good: it opens, still signed in. Bad: it closes by itself, or asks you to sign in.
- [ ] **N2. Notices and the alarm: tries 3 and 5 again.** The part that receives them is newer on both phones. Good: as there, also with HiCoach swiped away.
- [ ] **N3. An all-day event marked Busy** (iPhone, Daniel, after try 9). In the iPhone's Calendar make an all-day event on a day Lisa can book, and set **Show As** to **Busy**. Open HiCoach and wait a minute. Good: Lisa can't book that day. Then set it to **Free**, and do the same. Good: she can.
  Then look at the days with a birthday or a public holiday in your Calendar. Good: still open. This is new iPhone code that was never on an iPhone.
- [ ] **N4. Somebody new** (both phones). **Continue with Google** or **Continue with Apple**, with an account you didn't use in try 2. Good: "Only people of 18 and over have their own sign-in.", and **Make my account** works only after the tick.
- [ ] **N5. The next person on the phone** (both). With a HiCoach notice in the phone's list, sign out. Good: it is gone from the list.
- [ ] **N6. The same package again: try 7.** Good: "Buy another?" with **Buy another for S$750** and **Not now**. Press **Not now**: nothing is bought.
- [ ] **N7. Large text on Android 14 or later.** Daniel on Android with the phone's font size at its largest, Lisa on the iPhone. As Lisa, ask for a lesson as in try 3, and open Daniel's app. Good: no word is broken in two on the request ("Decline", "Accept"). Swipe back from the screen's edge: the request closes, and the page under it stays.
- [ ] **N8. The phone's own three buttons on Android 15 or later** (only if yours shows buttons and not a line). Good: dark on the light bar, also after you leave HiCoach and come back. They were on a pretend phone.
- [ ] **N9. The yellow lines are gone** (Android). Close the alarm of try 5 without answering, then open Lisa's Home in flight mode. Good: "Unlock your phone to use HiCoach." and "Last updated ..." have no yellow line under them.
- [ ] **N10. A phone abroad** (both). Set the phone's time zone to London by hand, and open **Schedule** as Daniel and a lesson as Lisa. Good: the lessons keep their times, and "Times are Singapore time." stands near the top. Set it back.
- [ ] **N11. Half-done work comes back** (both). As Daniel: his photo, **Weekly hours**, change one day, don't save. Go to the phone's home screen, then swipe HiCoach away, and open **Weekly hours** again. Good: "The hours you changed are still here. They aren't saved yet." Leave without saving.
- [ ] **N12. Two quick taps** (both) on **Cancel** on a lesson. Good: the sheet opens and stays, and nothing is cancelled.
- [ ] **N13. Less movement** (iPhone). Settings → Accessibility → Motion → **Reduce Motion**, then sign out. Good: the ball on the first page stands still.
- [ ] **N14. VoiceOver says what is wrong** (iPhone; step 7 of [A](joshua-steps.md#a-a-test-build-on-your-phones-about-an-hour) turns it on). As Lisa: **Account**, **Change password**, then the button **Change password** with both boxes empty. Good: it says "Type your current password."
- [ ] **N15. Share on an iPad,** if you have one. As Daniel, share your booking page. Good: Apple's list opens beside the button.

**New, and this test build can't show it:** that signing out also signs out hicoach.app's pages inside the app, because the app opens only the real hicoach.app inside itself; that a sign-in now lasts 30 days after its last use; and a parent
who takes over a child's sign-in, because the test site has no such child. The first belongs to the first build for the live server.

## Not in this hour

**When you have more time, with build 28:** the card from Thailand, `3569 5999 9909 7585`, which must be refused while the card before it stays. Then no signal, a photo and a video, moving a lesson with the calendar on, installing from a coach's page, and a holiday changed on two phones. The last five are numbers 8 to 11 and 13 of
"The tries on a test build" in [the roadmap](../roadmap.md). Its number 12, Google Calendar, waits for its key ([E](joshua-steps.md#e-google-calendar-20-minutes-then-googles-review)).

**Only with the next build:** the section above this one.

**Not before a second version is in the stores:** "Update required".

## How this page was made (26 Dec 2026)

Claude ran build 28's own code and the newest app in a browser at a phone's width, both against the server of 26 Dec, 11:20 am, with the sample people, and pressed tries 3, 4 and 7, with a stand-in for Airwallex. Names of
buttons and notices are copied from there. What is mended already was read in the changes since build 28, not seen on a phone. The pages of tries 2, 6 and 9 were read in the code. **Not seen by anybody:** a real notice, the lock screen, Google's, Apple's and the bank's own pages, a link that opens the app, and
the minutes, which are guesses.
