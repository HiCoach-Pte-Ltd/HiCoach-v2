# HiCoach beside the stores' rules (23 Dec 2026)

**Apple** was read on its own page on 23 Dec 2026: [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/),
last updated 16 Oct 2026. **Google's** policy pages (`support.google.com`, `play.google`) can't be opened from Claude's
machine. What stands below about Google comes from search results that quote those pages, so each point is **not checked on
Google's page**. Nothing here was tried on a real phone.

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

| Rule | In HiCoach | Result |
| --- | --- | --- |
| 1.2 Reporting, blocking, contact | Chats, reviews and coaches' profiles can be reported; a person can be blocked; staff see the reports in the admin panel | Fine |
| 1.2 and 1.5 A way to contact HiCoach | "Help and contact" in Account and in Settings | Added 23 Dec 2026 (#991) |
| 2.1 A sign-in for the reviewer, with the server on | Two sign-ins, made by a command | Fine once made on the live server |
| 2.3.1 New features named in the notes | `reviewer-notes.md` | Fine |
| 2.3.3 Pictures show the app in use | The app's own screens | Fine. Compare them with a phone |
| 2.3.7 A name of 30 characters at most, no prices or other apps' names in the texts | `texts.md` | Fine. For the pictures, see the table above |
| 2.3.8 No "For Kids" words, one icon everywhere | None used; one icon | Fine |
| 2.3.9 Made-up account details in pictures | Sample people only | Fine |
| 2.3.10 No other phone systems named | Apple's texts name none | Fine |
| 2.3.12 What's New lists the big changes | `texts.md` | Fine |
| 3.1.3(e) Lessons used outside the app aren't sold by in-app purchase | Card, through Airwallex | Fine. 3.1.3(d) is stricter for live group sessions; HiCoach's classes are in person, and the notes say so |
| 4.5.4 Notices are optional and not advertising | The app works without them, and none are adverts | Fine |
| 4.8 Another sign-in beside Google that keeps an email private | Sign in with Apple, always there on an iPhone | Fine |
| 4.9 Apple Pay | The app doesn't offer it; the website does | Doesn't apply |
| 5.1.1(i) A link to the policy inside the app | On the sign-in screen, in Account and in Settings | Added 23 Dec 2026 for people already signed in (#991) |
| 5.1.1(ii) Permission sentences that say why | Calendar and photo sentences say what is read and why | Fine |
| 5.1.1(iii) Only what is needed; the phone's own photo picker | It uses the phone's picker. No location, contacts, camera or microphone | Fine |
| 5.1.1(v) Closing an account inside the app | Last row of Account and of Settings. It waits while lessons, credit or money are open | Fine. The notes explain the wait |
| 5.1.1(v) Ending Sign in with Apple when an account closes | Built, off until Apple's key is stored | Joshua: section P of `joshua-steps.md`, before the release |
| 5.1.2(i) Say who gets personal data, and ask first | The sign-in screen links the policy | Joshua's words, with the policy |
| Screenshot sizes | [Apple's page](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/): iPhone and iPad 13-inch are required | Made |

## Google, point by point (not checked on Google's pages)

| Rule | In HiCoach | Result |
| --- | --- | --- |
| [Target API level](https://developer.android.com/google/play/requirements/target-sdk): new apps and updates must target Android 16 (API 36) from 31 Aug 2026. **This page was opened** | The bundle built on 23 Dec targets 36 | Fine |
| [16 KB memory pages](https://developer.android.com/guide/practices/page-sizes): from 1 Feb 2027 an update without them is refused. **This page was opened** | Every 64-bit library in the bundle built on 23 Dec has them | Fine |
| [Account deletion](https://support.google.com/googleplay/android-developer/answer/13327111): in the app, and at a web address | In the app, and `hicoach.app/account/close` once v2 is on hicoach.app | Fine then |
| [Content people write](https://support.google.com/googleplay/android-developer/answer/9876937): terms accepted first, reporting, blocking | "By continuing you agree to our terms and privacy policy." on the sign-in screen; reporting and blocking as above | The terms don't say what people may not post. Joshua's words to agree |
| [Payments](https://support.google.com/googleplay/android-developer/answer/9858738): services in person don't use Google's billing | Card, through Airwallex | Fine |
| [Full-screen notices](https://support.google.com/googleplay/android-developer/answer/13392821): declared, and only calling and alarm apps get them by themselves | The coach is asked, and gets a normal notice without it | The text for the form is in `reviewer-notes.md` |
| Permissions, read from the bundle built on 23 Dec | Internet and network state, notifications (with vibrate and wake), full-screen notices, Play's install referrer, and two for fingerprint that a library adds and the app never asks with. No location, contacts, camera, microphone or advertising ID | Fine |
| Data safety | `privacy-forms.md` | A draft |
| Pictures: 2 to 8 for phones, a feature graphic of 1024 × 500 | Made | Compare the sizes on the page |

## Not checked

- Anything on a real iPhone or Android phone.
- The names of buttons and questions in App Store Connect and Play Console: both need Joshua's sign-in.
- Google's policy pages, on Google's own site.
- What Airwallex's Android part collects, and what its WeChat Pay and Google Pay parts do. HiCoach uses neither.
- What the two listings say today: `apps.apple.com` and `play.google.com` can't be opened from here.
