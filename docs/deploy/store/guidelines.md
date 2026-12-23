# HiCoach beside the stores' rules (24 Dec 2026)

**Apple** was read on its own page on 23 Dec 2026: [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/),
last updated 16 Oct 2026. **Google's** policy pages (`support.google.com`, `play.google`) can't be opened from Claude's
machine. What stands below about Google comes from search results that quote those pages, so each point is **not checked on
Google's page**. Nothing here was tried on a real phone.

On 24 Dec 2026 Claude went through the app in a browser as a reviewer would, with only the notes and the two sign-ins. **Pass**: nothing to do.
**Risk**: could be asked about or refused. **Fail**: would break the rule as things stand.

## What a store could refuse

| Risk | Rule | Today | What settles it |
| --- | --- | --- | --- |
| **High until done** | Apple 1.2: an app with chat needs "a method for filtering objectionable material from being posted" | Built, but it checks nothing until the list of words is on the live server | Joshua approves the list and stores it (`docs/deploy/live.md`, `live-blocked-words`) before sending the app in |
| **High until done** | The same rule | The filter reads chats, reviews and coaches' profiles. It doesn't read a group class's title and description, which are public | Your yes to Q18 (`docs/decisions-to-check.md`). It is built and waits in #1063 |
| **High until done** | Apple 5.1.1(i): the policy must "explain its data retention/deletion policies and describe how a user can revoke consent and/or request deletion" | `hicoach.app/privacy` says neither | Joshua's words to agree. The facts are in `docs/data-retention.md` |
| **Medium** | Apple 5.1.1(v): apps may not require personal information "except when directly relevant to the core functionality of the app". 5.1.1(x): asking for contact details must be optional | The WhatsApp number is asked for before anything else and can't be skipped | Joshua decided that the number is part of signing up and not optional (`docs/requirements.md`, "WhatsApp numbers"). The reason is in `reviewer-notes.md` |
| **Low** | Apple 5.1.1(v): "if your app doesn't include significant account-based features, let people use it without a login" | Everything needs a sign-in, Find a coach too. Bookings, payments and chat do belong to an account | The reason is in the notes |
| **Low** | Apple 5.1.4(a): apps may ask for a birthdate only to comply with children's privacy laws | A child's year of birth, not the date, asked of the parent | Yours. The year could be made optional or dropped |
| **Medium** | Apple 2.1: the reviewer must be able to try the app | Only cards issued in Singapore are taken, so a reviewer abroad can't add one, and can't finish a booking | The notes say so before they try. Keep a video of a card being added ready, in case Apple asks |
| **Low** | Apple 2.3.7: screenshots "should not include prices" | Three pictures show what a lesson costs or earns, because those screens do: `student-2`, `student-3` and `coach-4`. None is the price of the app | Nothing, unless Apple asks. Then leave those three out |
| **Low** | Apple 2.1: the reviewer must see the app's features | Find a coach is empty until a real coach is on the live server | One real coach listed before the app is sent in (section O, step 9). Failing that, the notes send the reviewer to "Your coach" on Home |

## Apple, point by point

| Rule | What HiCoach does | Where the reviewer sees it | Result |
| --- | --- | --- | --- |
| 1.2 "A method for filtering objectionable material from being posted" | A filter for chats, reviews and coaches' profiles | Sending such a word in a chat | **Fail** until the list of words is on the live server and Q18 is a yes (table above) |
| 1.2 "A mechanism to report offensive content" | A chat, a review and a coach's page can each be reported. What a coach writes about a class is reported on the coach's page | Chat, the three dots. Foot of the coach's page | Pass |
| 1.2 "... and timely responses to concerns" | Reports are listed in the admin panel, and staff look each day (`docs/staff-handbook.md`). Nobody is told by phone or email when one comes in | The notes say "Our staff read the reports", with no time | **Risk.** Yours: a time you can keep, such as 24 hours. Then it goes in the notes |
| 1.2 "The ability to block abusive users" | Each side can block the other. Staff can switch an account off | Chat, the three dots | Pass |
| 1.2 and 1.5 Contact details easy to find | "Help and contact" | Account; Settings for a coach | Pass |
| 2.1 A sign-in that works on the day, with the server on | Two sign-ins, made by a command. Their lessons and requests used to run out after 5 to 10 days; now they last about a month | The sign-in screen | Pass, once made on the live server |
| 2.1 Seeing a booking to the end | A student's own booking needs a Singapore card. Without one: the coach accepts a request, or books a lesson as confirmed, and the student sees it booked | "A booking to the end, without a card" in the notes | Pass for the booking. **Risk** for the card itself: keep the video ready |
| 2.3.1 New features named in the notes | `reviewer-notes.md` | The notes | Pass |
| 2.3.3 and 2.3.9 Pictures show the app in use, with made-up people | The app's own screens | The store page | Pass. Compare them with a phone |
| 2.3.7 A name of 30 characters at most, no prices or other apps' names | `texts.md` | The store page | Pass for the words. **Risk** for three pictures (table above) |
| 2.3.8 No words that say the app is mainly for children | "For students, parents and coaches"; "Parents book lessons for their children" | The store page | Pass |
| 2.3.10 No other phone systems named | None in Apple's texts | The store page | Pass |
| 3.1.1 Features and content inside the app are sold by in-app purchase | Nothing in the app is unlocked by paying. Credit is hours of lessons, and buys nothing in the app | Buy a package | Pass |
| 3.1.3(d) Live services to a few or to many people at once "must use in-app purchase" | That is for services given through the app. HiCoach's classes are at a court, and every class has a place | A class's page, "Place" | Pass. The notes say that nothing is taught online |
| 3.1.3(e) Services "consumed outside of the app" must not use in-app purchase | Card, through Airwallex | The description ("Lessons take place in person"), the notes, and the package page, which since 24 Dec says "your tennis lessons in person" | Pass. Before that, no page where a student pays said "in person" |
| 4.5.4 Notices are optional and not advertising | The app works without them | After signing in | Pass |
| 4.8 Another sign-in beside Google that keeps an email private | Sign in with Apple | The sign-in screen, under Google | Pass |
| 5.1.1(i) The policy says how long data is kept and how to have it deleted | `hicoach.app/privacy` says neither | The sign-in screen, Account and Settings link it | **Fail** until Joshua agrees the words (table above) |
| 5.1.1(ii) Sentences that say why a permission is asked | Calendar and photos | When the feature is used | Pass |
| 5.1.1(iii) Only what is needed; the phone's own photo picker | No location, contacts, camera or microphone | | Pass. The camera sentence Apple may want is P26 |
| 5.1.1(v) No personal details that aren't needed | The WhatsApp number can't be skipped | The first screen for a new account | **Risk**, decided by Joshua. The reason is in the notes |
| 5.1.1(v) Closing an account inside the app, whole and not only paused | It closes at once, and says what is deleted and what is kept | Account or Settings, last row | Pass. A new account closed to the end; the two samples list what is still open |
| 5.1.1(v) Ending Sign in with Apple when an account closes | Built, off until Apple's key is stored | Not seen | **Risk** until section P of `joshua-steps.md` is done |
| 5.1.2(i) "Clearly disclose where personal data will be shared with third parties", and ask first | The sign-in screen links the policy | The sign-in screen | **Risk.** Joshua's words, with the policy |
| 5.1.4 Children's details | Not in the Kids Category. A parent gives a child's name and year of birth; a child has no sign-in | "A new child" when booking; Account, "Your children" | **Risk**, low: the year (table above). See "Children" below |

## Children

What was read on Apple's pages on 24 Dec 2026: [age ratings](https://developer.apple.com/help/app-store-connect/reference/age-ratings-values-and-definitions/)
and [age requirements in Singapore](https://developer.apple.com/news/?id=f5zj08ey).

- **Apple's rating isn't who the app is for.** It says what is in the app. Chat and people's own words fit even the lowest rating there, 4+.
  Answer the questions as they are, and let the form work the rating out.
- **Don't raise Apple's rating to 18+ yourself.** Since 24 Feb 2026 Apple blocks an 18+ app in Singapore for anyone it hasn't confirmed
  is an adult. Some parents would be stopped from downloading HiCoach.
- **Google asks who the app is for:** 18 and over, as in `age-forms.md`. Its Families rules are for apps with children among those ages (from
  search results, not checked on Google's page).
- Google may also offer to keep out people it knows to be under 18 ("Restrict minor access"). It isn't asked for. Leave it off unless you want it.
- **Under 13, and 13 to 17:** the app has no sign-in for them and no words to them. Nothing asks a new person's age until your answer to Q17.

## Google, point by point (not checked on Google's pages)

`support.google.com` and `play.google.com` are blocked from Claude's machine. The rules below are as search results quoted them on 24 Dec 2026.

| Rule | What HiCoach does | Where the reviewer sees it | Result |
| --- | --- | --- | --- |
| [Target API level](https://developer.android.com/google/play/requirements/target-sdk): Android 16 (API 36) from 31 Aug 2026. **This page was opened** | The bundle built on 23 Dec targets 36 | The build | Pass |
| [16 KB memory pages](https://developer.android.com/guide/practices/page-sizes): from 1 Feb 2027 an update without them is refused. **This page was opened** | Every 64-bit library in the bundle built on 23 Dec has them | The build | Pass |
| [Closing an account](https://support.google.com/googleplay/android-developer/answer/13327111): in the app, and at a web address that names the app, shows the steps, and says what is kept | In the app, and `hicoach.app/account/close`. Signed out, that page used to show only a sign-in box; since 24 Dec it has the steps, what is deleted and what is kept | The web address on the Data safety form | Pass, once v2 is on hicoach.app |
| [Sign-in for the review](https://support.google.com/googleplay/android-developer/answer/15748846): always works, from any country, with no code to wait for | Email and password, no code | App access | Pass, once made on the live server |
| [Content people write](https://support.google.com/googleplay/android-developer/answer/9876937): terms accepted first, and the terms say what isn't allowed | "By continuing you agree to our terms and privacy policy." The terms don't say what people may not post | The sign-in screen, then the terms | **Fail** until Joshua agrees the words |
| The same: reporting, blocking, and acting in time | As Apple's 1.2 above | Chat, the coach's page | Pass, with the same risk about time |
| [Payments](https://support.google.com/googleplay/android-developer/answer/9858738): Google's billing isn't for "physical services" | Card, through Airwallex | Buy a package | Pass |
| [Full-screen notices](https://support.google.com/googleplay/android-developer/answer/13392821): declared, and only calling and alarm apps get them by themselves | The coach is asked, and gets a normal notice without it | The declaration, in `reviewer-notes.md` | Pass |
| Permissions, read from the bundle built on 23 Dec | Internet and network state, notifications (with vibrate and wake), full-screen notices, Play's install referrer, and two for fingerprint that a library adds and the app never asks with. No location, contacts, camera, microphone or advertising ID | The build | Pass |
| Families | Adults only; children's details come from a parent | Target audience and content | Pass, from search results. Check on the form |
| Pictures: 2 to 8 for phones, a feature graphic of 1024 × 500 | Made | The store page | Compare the sizes on the page |

## Not checked

- Anything on a real iPhone or Android phone.
- The names of buttons and questions in App Store Connect and Play Console: both need Joshua's sign-in.
- Google's policy pages, on Google's own site.
- What Airwallex's Android part collects, and what its WeChat Pay and Google Pay parts do. HiCoach uses neither.
- What the two listings say today: `apps.apple.com` and `play.google.com` can't be opened from here.
