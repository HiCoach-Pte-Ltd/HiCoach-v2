# The privacy forms of both stores, question by question (draft, 23 Dec 2026)

**For Joshua. These are facts from the code, not legal advice, and not a change to the privacy policy.**
Both forms are declarations by HiCoach, so the last word on each tick is yours.

Where the facts come from: the app's code and its packages, the server's tables, `docs/data-retention.md`, and
Airwallex's own page. Apple's list and definitions were read on its page
[App privacy details](https://developer.apple.com/app-store/app-privacy-details/) on 23 Dec 2026. Google's help pages can't be
opened from Claude's machine: its names, questions and definitions below are from memory and search results. **Not checked.**

## What HiCoach collects

For every row HiCoach keeps the data on its server, linked to the person, to make the app work. None is used for tracking or
advertising.

| In HiCoach | Tick at Apple | Tick at Google (check on the page) | Must a person give it? |
| --- | --- | --- | --- |
| Name on the account; a child's name | Name | Name | Yes. A child's only to book for a child |
| Email | Email Address | Email address | Yes |
| WhatsApp number | Phone Number | Phone number | Yes |
| The place of a lesson, and where a coach's trips start, picked by name or address | Physical Address | Address | Optional |
| HiCoach's number for the account; Google's or Apple's sign-in ID | User ID | User IDs | Yes |
| A coach's bank account: the number goes through HiCoach to Airwallex, and HiCoach keeps the bank and the last 4 digits. A card: typed into Airwallex's screen, and HiCoach keeps its kind, last 4 digits, expiry and country | Payment Info | User payment info | Only to book or be paid |
| Lessons, packages, payments and refunds | Purchase History | Purchase history | Yes, once a person books |
| Chat between a student and a coach | Emails or Text Messages | Other in-app messages | Optional |
| A coach's profile photo and showcase video; a photo sent with a disagreement | Photos or Videos | Photos, Videos | Optional |
| A PDF sent with a disagreement | Other User Content | Files and docs | Optional |
| Reviews, notes, reports, a coach's profile, what a coach writes about a class, what each side writes when they disagree | Other User Content | Other user-generated content | Optional |
| Busy times from Apple Calendar: start and end only, iPhone only | Other Data Types | None: the Android app doesn't read the phone's calendar | Optional |
| A child's year of birth | Other Data Types | Other info | Only to add a child |
| When the person last used HiCoach; when and how they signed in or set a new password (kept 1 year) | Product Interaction | App interactions | Yes |
| The coaches a student keeps as favourites | Product Interaction | App interactions | Optional |
| Someone a coach invites: the name and WhatsApp number the coach types. Kept until they join the coach, or 90 days | Name, Phone Number | Name, Phone number | Optional |
| The phone's address for notices (Firebase's token), its kind and the app's version | Device ID | Device or other IDs | Only with notices on |
| Crash reports: **not today**. Only once section N of `joshua-steps.md` is done; not linked to the person | Crash Data | Crash logs | Yes, then |

This table and `mobile/ios/Runner/PrivacyInfo.xcprivacy`, the same facts inside the iPhone app, change together.

## What the packages in the app collect for themselves

| Package | What its maker says | What it adds to the forms |
| --- | --- | --- |
| Airwallex, card form, iPhone | [Its page](https://www.airwallex.com/docs/payments/integration-options/mobile-app-checkout/airwallex-ios-sdk-privacy-details), read 23 Dec 2026: payment info, contact info and a user ID, for the app to work; and product interaction "for analytics and fraud prevention", not linked to the person and not for tracking. The privacy file inside version 6.7.0, the one HiCoach uses, says more: product interaction, user ID and device ID, each for the app to work **and for analytics**, linked to the person | **Analytics**, as a second purpose for Product Interaction, User ID and Device ID. HiCoach's own ticks already cover the rest |
| Airwallex, card form, Android | No such page was found. Read from the code inside HiCoach's Android app, 24 Dec 2026: from the moment the card form opens, its fraud part sends a number for the phone, the phone's make and model, Android version, language, time zone, the SIM's country, and the app's name and version. A second part sends which card screens were seen, and errors | Covered by Device ID and App interactions, both also for **Fraud prevention, security and compliance** and **Analytics**. Whether errors count as "Crash logs" or "Diagnostics": `airwallex-emails.md`, number 5 |
| Firebase Cloud Messaging (notices) | Search results quoting Firebase's page: the app's version, and an ID for the installation. The page itself can't be opened from here | Covered by Device ID. Not checked on its page |
| Google sign-in | Its iPhone privacy file lists no collected data | Covered by Name, Email Address and User ID |
| Photo picker, video player, links, sharing, calendar | Nothing is sent anywhere by them, from their privacy files and code | Nothing |
| Play Install Referrer (Android) | The app reads from Google Play which coach's link led to the install, and uses only the coach's name, on the phone | Nothing leaves the phone. Yours to confirm |
| Analytics, ads | There is no such package | Nothing |

## Apple: App Privacy, in the form's order

App Store Connect → HiCoach → **App Privacy → Data Types → Edit**. The answers there today are v1's.

**1. "Do you or your third-party partners collect data from this app?"** Yes.

**2. Tick these, and leave the others empty.**

| Group | Tick | Leave empty, and why |
| --- | --- | --- |
| Contact Info | Name, Email Address, Phone Number, Physical Address | Other User Contact Info: none. An invited person's number is under Phone Number |
| Health & Fitness | | None asked for |
| Financial Info | Payment Info | Credit Info: none. Other Financial Info: see the questions below |
| Location | | The app never asks where the phone is |
| Sensitive Info | | None asked for |
| Contacts | | The app doesn't read them |
| User Content | Emails or Text Messages, Photos or Videos, Other User Content | Audio, gameplay: none. Customer Support: the app has no support form; people write an email |
| Browsing History | | None |
| Search History | | See the questions below |
| Identifiers | User ID, Device ID | |
| Purchases | Purchase History | |
| Usage Data | Product Interaction | Advertising Data, Other Usage Data: none |
| Diagnostics | | Crash Data only once section N is done. Others: none |
| Surroundings, Body | | None |
| Other Data | Other Data Types | |

**3. For each one ticked, Apple asks three things.**

| Question | Answer |
| --- | --- |
| How is it used? | **App Functionality** for all. For **Product Interaction**, **User ID** and **Device ID** tick **Analytics** too (Airwallex) |
| Is it linked to the user's identity? | **Yes** for all |
| Is it used for tracking? | **No** for all |

**4. Privacy Policy URL:** `https://hicoach.app/privacy`. Then **Publish**.

## Google: Data safety

**Every question and every Google name here is from memory: check each on the page.** The answers are facts about HiCoach.
If a question reads differently, trust the page.

Play Console → HiCoach → **Policy → App content → Data safety → Manage**.

| Question (check on the page) | Answer |
| --- | --- |
| Does your app collect or share any of the required user data types? | Yes |
| Is all of the user data collected by your app encrypted in transit? | Yes. The app talks to the server and to Airwallex over https only |
| How can people create an account? | With Google or Apple ("OAuth"). People moved from the old app can also sign in with an email and password |
| Address to delete an account | `https://hicoach.app/account/close`. It works once v2 is on hicoach.app: don't save it earlier |
| Can people ask for some data to be deleted without closing the account? | Yours to answer. In the app they can take away a child with no lessons, a calendar, and a coach's photo or video. There is no button for all of it |
| Which data types? | The third column of the first table |
| For each: collected, shared, or both? | Collected. "Shared": see the questions below |
| For each: kept, or only used for a moment ("ephemeral")? | Kept |
| For each: required, or can people choose? | The last column of the first table |
| For each: why is it collected? | **App functionality** for all. **Account management** too for name, email, phone number and user IDs. **Fraud prevention, security and compliance** and **Analytics** too for app interactions and device IDs (Airwallex, table above) |

### The ticks, one by one

Tick only these. For **every** one: **Collected**, and **not** processed "ephemerally" (HiCoach keeps it). "Fraud prevention" is short for **Fraud
prevention, security and compliance**.

| Group | Tick | Required? | Why it is collected | Because |
| --- | --- | --- | --- | --- |
| Personal info | **Name** | Required | App functionality, Account management | The name on the account and a child's name |
| Personal info | **Email address** | Required | App functionality, Account management | Signing in, and HiCoach's emails |
| Personal info | **User IDs** | Required | App functionality, Account management | HiCoach's number for the account, and Google's or Apple's sign-in ID |
| Personal info | **Address** | People can choose | App functionality | The place of a lesson, and where a coach's trips start |
| Personal info | **Phone number** | Required | App functionality, Account management | The WhatsApp number, asked when signing up |
| Personal info | **Other info** | People can choose | App functionality | A child's year of birth, only for people who add a child |
| Financial info | **User payment info** | People can choose | App functionality | A card is only needed to book, a bank account only to be paid |
| Financial info | **Purchase history** | Required | App functionality | Lessons, packages, payments and refunds. It can't be switched off |
| Messages | **Other in-app messages** | People can choose | App functionality | The chat |
| Photos and videos | **Photos** | People can choose | App functionality | A coach's photo, and a photo about a disagreement |
| Photos and videos | **Videos** | People can choose | App functionality | A coach's showcase video |
| Files and docs | **Files and docs** | People can choose | App functionality | A PDF about a disagreement |
| App activity | **App interactions** | Required | App functionality, Analytics, Fraud prevention | When the person last used HiCoach, how they signed in, a student's favourite coaches. Analytics and fraud: Airwallex's card form |
| App activity | **Other user-generated content** | People can choose | App functionality | Reviews, notes, reports, a coach's profile |
| Device or other IDs | **Device or other IDs** | People can choose | App functionality, Analytics, Fraud prevention | The phone's address for notices, only with notices on. Analytics and fraud: Airwallex's card form |

**"Shared": your answer to question 6 below.** Search results that quote
[Google's help page](https://support.google.com/googleplay/android-developer/answer/10787469) on 24 Dec 2026 say that data sent to a "service
provider", a company that handles it for you and on your instructions, isn't "sharing". Google and Amazon run HiCoach's notices, storage and emails.
Whether Airwallex uses what its card form sends only for HiCoach, or also for itself, isn't known: `airwallex-emails.md`, number 5, asks it.
Wait for that answer before you press Submit. If Google's page says something else, send Claude a picture.

**Leave these empty, and why**

| Group or tick | Why |
| --- | --- |
| Location | The app never asks where the phone is |
| Race, beliefs, sexual orientation; Health and fitness; Contacts; Audio; Web browsing | The app doesn't ask for or read any of them |
| Credit score, Other financial info | No credit score. A coach's earnings are question 4 below |
| Emails, SMS or MMS | HiCoach reads neither. Its own chat is "Other in-app messages" |
| Calendar events | The Android app doesn't read the phone's calendar. Google Calendar is question 7 below |
| In-app search history, Installed apps, Other actions | Not kept, not read, none. Searches are question 5 below |
| Crash logs, Diagnostics | HiCoach's own crash reports are off until section N of `joshua-steps.md`. Airwallex's card form sends errors: ask it first (`airwallex-emails.md`, number 5), and add the tick when it says so |

## Who else gets some of it

| Who | What |
| --- | --- |
| Airwallex | Cards, coaches' bank accounts and names, payments |
| Google | Notices through Firebase; places typed in and trips between places; lessons and busy times for people who connect Google Calendar; storage and the server itself |
| Apple | Notices to iPhones |
| Amazon | Sends HiCoach's emails |
| Coaches | The name and WhatsApp number of a student they have a lesson or a chat with |
| Students | The WhatsApp number of a coach they have a lesson, a lesson link or a chat with |
| Anyone | A coach's profile, photo, video, rates and reviews |

## Questions for Joshua

1. **The privacy policy says nothing about how long data is kept, or how to ask for it to be deleted.** Apple's guideline
   5.1.1(i) asks for both. Words to agree or change: `privacy-policy-proposal.md`.
2. **The policy doesn't name** a child's year of birth, a coach's bank account, the phone's address for notices, when a
   person last used HiCoach, the coaches they keep as favourites, or the name and number a coach types to invite someone who isn't on
   HiCoach yet. Both forms do.
3. **Airwallex's analytics.** Search results quoting Airwallex say that a business must tell its customers that Airwallex
   collects this data, and link to Airwallex's policy. HiCoach's policy names Airwallex only as the holder of card numbers.
4. **A coach's earnings and withdrawals.** HiCoach works them out itself; the coach doesn't type them in. Are they "Other
   Financial Info" (Apple: "salary, income, assets, debts")? Not ticked above.
5. **Searches.** A place typed into the app goes to Google to find it. The sport and area picked in Find a coach go to HiCoach's
   server for the answer and aren't kept with the person. Is that "Search History"? Not ticked above.
6. **Google's word "shared".** It leaves out companies that handle data for you (above). Do Google and Amazon do that for HiCoach?
   Recommended: yes, and "Shared" stays empty for them. For Airwallex, wait for its answer to email 5.
7. **Google Calendar.** The server reads busy times from Google, not the app from the phone. Does that need a tick under
   Google's "Calendar events"? Not ticked above.
8. **Internet addresses.** The server's own log keeps them for 30 days. The app's code uses them only to slow down too many
   tries. Neither form has a box that plainly fits.
