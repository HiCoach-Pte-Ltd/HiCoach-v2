# Words proposed for the privacy policy (23 Dec 2026)

**A proposal, not the policy. Nothing on hicoach.app changes until Joshua agrees.** The policy people read today is
`hicoach.app/privacy`.

Apple asks that a policy says how long data is kept, how it is deleted and how to take back a permission
([guideline 5.1.1(i)](https://developer.apple.com/app-store/review/guidelines/), read 23 Dec 2026). HiCoach's says none of
these in general today; its calendar parts say it for calendars.

How to answer: "yes" to all, or the numbers to leave out or change. Then the questions at the end.

"Retention" below is `docs/data-retention.md`, which you approved on 11 Dec 2026.

## How long we keep it

| No. | Proposed sentence | Source |
| --- | --- | --- |
| 1 | Lessons, packages and payments: 7 years, because the law requires it. | Retention, "The schedule"; the closing screen says the same (`Identity::CloseAccount`) |
| 2 | Messages between students and coaches: 2 years after each was sent. | Retention; `Retention::CHAT_FOR` |
| 3 | Photos and PDFs you send when you disagree about a lesson: 2 years after you sent them. What you wrote is kept with the lesson. | Retention; `Disagreements::Files` |
| 4 | Reports, and blocks in a chat: until 2 years after your account or the other person's closes. | Your answer of 22 Dec for chats; `Retention::REPORTS_AFTER_CLOSING`. "Reports" in general needs your yes to Q8 |
| 5 | Notices in the app, and the record of those sent to your phone: 90 days. | Retention; `Retention::NOTICES_FOR` |
| 6 | Busy times from your calendar: until a day after each has passed, or until you disconnect the calendar. | Retention; `Coach::DayHours.sweep`, `GoogleCalendar::Disconnect` |
| 7 | A coach's profile picture and showcase video: until you replace or remove them, or close your account. | Retention; `Coach::Media`, `Coach::CloseAccount` |
| 8 | A record of when you signed in or set a new password, how (Google, Apple or your password), and whether in the app or on hicoach.app: 1 year. | Retention; `SecurityEvent`, `Retention::SECURITY_LOG_FOR` |
| 9 | Backups of our database: 14 days. Something we delete can still be in a backup for that long. | Retention; `docs/deploy/live.md` sets it. To be checked once the live server is up |

## Closing your account

| No. | Proposed sentence | Source |
| --- | --- | --- |
| 10 | You can close your account yourself: in the app, under Account (students and parents) or Settings (coaches), or at hicoach.app/account/close. | `CloseAccountScreen`; `Web::AccountClosuresController`. The web address works once v2 is on hicoach.app |
| 11 | If something is still open, such as a coming lesson, unused credit or money owed, the page lists it, and you finish that first. | The `outstanding` lists of `Coach::CloseAccount` and `Student::CloseAccount` |
| 12 | We delete at once: your password, your WhatsApp number, your Google or Apple sign-in, your calendar connection and its busy times, your phone's address for notices and, for a coach, the profile picture and showcase video. You are signed out everywhere. If we still have money to give back to you, your WhatsApp number stays until that is done. | Retention, "Closed accounts"; `Identity::CloseAccount` |
| 13 | We can no longer charge your saved card. | `Student::CloseAccount#delete_outside` |
| 14 | Your name and email stay on your lessons and money records for 7 years, because the law requires it. The people you had lessons or chats with still see your name there. | The closing screen, word for word |
| 15 | If nobody uses an account for 3 years and nothing is open on it, we email you. If you still don't use it in the next 30 days, we close it in the same way. | Retention, "Inactive accounts"; `Identity::Inactive` |

## Changing your mind

| No. | Proposed sentence | Source |
| --- | --- | --- |
| 16 | Calendars: disconnect at any time, as the Google Calendar and Apple Calendar parts say. | Already in the policy |
| 17 | Notifications: turn them off for HiCoach in your phone's settings. | Each phone's own setting; the app works without them |
| 18 | Google or Apple sign-in: take HiCoach off the list in your Google Account, or under Sign in with Apple in your iPhone's Settings. This doesn't close your HiCoach account. | Google's and Apple's own settings; the names of their buttons weren't checked on a phone |
| 19 | To ask for a copy of your data, a correction or a deletion, write to hello@hicoach.app. | The policy's "Contact" already takes "questions or requests about your data" |

## The other missing sentences

| No. | Proposed sentence | Source | On today? |
| --- | --- | --- | --- |
| 20 | If you post a review anonymously, we hide your name from the coach and from everyone else who uses HiCoach. We still keep a record of who wrote it, and HiCoach's staff can see it. A coach may still be able to guess from what you write or when you post it. | `docs/roadmap.md`, "Anonymous reviews", word for word; `Reviews::Shown` | Yes |
| 21 | In the iPhone app, you type your card into Airwallex's form. Airwallex says that it also collects how the form is used and details of your phone, such as its type and system version, to prevent fraud and improve its products, and that it never uses this for advertising. | [Airwallex's page about its iPhone part](https://www.airwallex.com/docs/payments/integration-options/mobile-app-checkout/airwallex-ios-sdk-privacy-details), read 23 Dec 2026. Link: [its privacy policy](https://www.airwallex.com/sg/terms/privacy-policy) | Yes |
| 22 | If something goes wrong in the app or on our server, a report may go to Sentry, a service that shows us where the fault is. It says what kind of error it was, where in our code it happened, and the version of the app and of your phone's system. It doesn't contain your name, email address, phone number or messages. | Section N of `docs/deploy/joshua-steps.md`; `CrashReports` | **No.** Off until Sentry's address is set |
| 23 | If you sign in with Apple, we keep one encrypted code from Apple until you close your account, so that we can end the sign-in at Apple too. | `Identity::AppleLinks` | **No.** Off until Apple's key is set, and needs your yes to Q9 |

## Questions for Joshua

The code and Retention disagree here, or Retention is silent, so no sentence is proposed.

| | Question | How it is today | Recommended |
| --- | --- | --- | --- |
| A | Names and emails after 7 years | Retention says they come off the records. That isn't built. New records reach 7 years in 2033 at the earliest; those moved from the old app sooner | Build it before then, and add the sentence when it is built |
| B | What else stays when an account closes | The WhatsApp number, the Google or Apple sign-in ID, children's profiles, and the last 4 digits of a card and a bank account stay. Retention names none of them | Delete the WhatsApp number at once. Delete a child's birth year too, but only when no other parent is linked: the other parent still sees it under "Your children", and so do staff. No class has an age limit, so nothing else uses it. Keep the last 4 digits with the payments, for 7 years. Decide the sign-in ID after asking what the import and a second sign-up need from it |
| C | Reviews | They stay for as long as HiCoach does. When the writer closes their account, the name is no longer shown. Retention has no row | Keep it so, and add a row and a sentence |
| D | Visits to a coach's booking page | Each is kept with a made-up number, with no end. Retention has no row | Keep 1 year, as long as the number itself lasts in the browser, then only totals |
| E | Crash reports: 90 or 30 days | Retention says 90. Section N recommends Sentry's free plan, which keeps 30 | Say "up to 90 days", which is true for both |
| F | Firebase Analytics | Retention and `docs/requirements.md` list it. The app doesn't have it | Take the row out of Retention until it is built. Say nothing about it in the policy |
| G | Airwallex on Android | No page of Airwallex's about its Android part was found | Ask Airwallex, then make sentence 21 say "in the app" |
| H | What the policy's list of data leaves out | A child's year of birth, a coach's bank account, the phone's address for notices, when a person last used HiCoach, a student's favourite coaches, and the name and WhatsApp number a coach types to invite someone. Both stores' forms name them. The last is about people who may never join; it goes when they join that coach, or after 90 days (`InvitedStudent`), and Retention has no row for it | Add them to "What we collect", and the 90 days to Retention |
| I | "Because the law requires it" (sentences 1 and 14) | Retention found 5 years in the law (Companies Act s 199, and the tax office, which counts from a later date) and chose 7 to be safe. That is for money records; it keeps lessons as their proof. The closing screen says "because the law requires it" today | Say "for our tax and accounting records" in both sentences and on the closing screen, unless you have 7 years confirmed for each kind of record |
