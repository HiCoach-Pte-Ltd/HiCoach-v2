# HiCoach v2 — Product & Technical Requirements

Nov 1, 2026 · @Joshua Tan Kai Le

## Purpose and sources

HiCoach v2 rebuilds the live app with a new UI and user experience. The mobile app stays on Flutter but is coded as a new project in a fresh repo, not built on the current hicoach-mobile code (Decided, 1 Dec 2026); parts that still fit, such as the Firebase setup, the force-update check and the Google Maps screens, can be copied over (Recommended), the backend stays on Ruby on Rails and is also coded as a new project in a fresh repo (Decided, 1 Dec 2026), hosting moves from AWS to Google Cloud, and payments move from Stripe Connect to Airwallex. Existing data must be kept, including students' recurring lessons.

Nothing in this document is assumed. Every rule carries one of five labels:

| Label | Meaning |
| --- | --- |
| Decided | Joshua decided it for v2 (1 Nov 2026) |
| Stated policy | Joshua stated it as HiCoach policy in an earlier chat (Jan 2026); not yet re-confirmed for v2 |
| Recommended | Claude's recommendation, which Joshua asked for; his to accept or change |
| Current app | How the live app works today, read from the code. Reference only, not a v2 requirement |
| Open | Not decided. Listed in Open decisions at the end |

Sources:

- Joshua's answers in this chat (1 Nov 2026) and his earlier HiCoach chats (Jan 2026).
- Backend repo HiCoach-Pte-Ltd/hicoach-app (Rails, commit dda3d2d) and mobile repo HiCoach-Pte-Ltd/hicoach-mobile (Flutter, commit afd575b).
- Golden Owl Solutions handover document (15 Dec 2025), sitemap, infrastructure diagram and database diagram. Where the database diagram and the code differ, the code's schema is used.

## Tech stack

Four parts of the stack are decided: Flutter for the mobile app (changed from React Native on 1 Dec 2026; the coach app is built for the browser first, then Android and iOS from the same code, Decided 7 Dec 2026), Ruby on Rails for the backend, Google Cloud for hosting, and Airwallex for payments. v2 adds a student web app at hicoach.app/explore, where students browse coaches, book and pay, and open payment links, and Google Calendar sync. The Google Cloud services below are decided too.

| Layer | Current app | v2 | Label |
| --- | --- | --- | --- |
| Mobile app | Flutter 3.35.3 (Dart 3.9.2), app version 1.1.3, bundle ID com.app.hiCoach | Flutter | Decided |
| Coach web app | None | The Flutter coach app built for the browser, built first: the Android and iOS apps follow from the same code once it is done (Joshua, 7 Dec 2026). Address: coach.hicoach.app; hosting: Firebase Hosting, like the website (both Decided, Joshua, 7 Dec 2026). Until cutover it is a test site for Joshua and testers, connected to a test backend (staging) with made-up data; at cutover it switches to the live backend (Decided, 7 Dec 2026; setup in `docs/deploy/staging.md`). The API lets that address call it (CORS) | Decided |
| Student web app | None | Student web app for browsing coaches, booking, paying and payment links; students need no mobile app. Built as Rails pages with Hotwire inside the Rails backend, and served at hicoach.app/explore (both Decided; address decided 2 Dec 2026) | Decided |
| Backend | Ruby on Rails 8.0.2, Ruby 3.4.1 | Ruby on Rails | Decided |
| Hosting | AWS Elastic Beanstalk running Docker (production), Portainer (staging) | Google Cloud Run | Decided |
| Database | PostgreSQL on AWS RDS | Cloud SQL for PostgreSQL | Decided |
| Background jobs, cache, chat updates | Sidekiq with Redis on AWS ElastiCache | Rails Solid Queue, Solid Cache and Solid Cable on PostgreSQL; no Redis | Decided |
| File storage | AWS S3 | Cloud Storage | Decided |
| Payments | Stripe Connect, Express connected accounts for coaches | Airwallex, with all payments collected into HiCoach's own Airwallex account and coaches paid out from it; cards, plus PayNow for package purchases | Decided |
| Calendar | None | Google Calendar API, read and write, for coaches and students | Decided |
| Chat | Rails Action Cable over websockets | Kept, with booking from chat | Decided |
| Push notifications | Firebase Cloud Messaging | Keep Firebase Cloud Messaging | Decided |
| Maps and places | Google Maps, Google Places API | Google Maps for travel distance (Decided); keep Google Maps and Places for maps and address search (Decided) | Decided |
| Admin panel | Rails web app at admin.hicoach.app | Kept; also shows student–coach chats | Decided |
| Login | Email and password with email OTP; Apple and Google sign-in (Devise, JWT) | Sign-up: Google or Apple only. Login: Google, Apple, or email and password for existing students and coaches | Decided |
| Monitoring and analytics | Sentry, Firebase Analytics, AppsFlyer | Keep Sentry and Firebase Analytics (Decided). Deep links (Decided): HiCoach builds its own links that open a coach's profile and similar pages, with no AppsFlyer for now. Web app: the link opens the page directly. Android: the coach is remembered through a fresh install using Google Play's install referrer. iOS: the link opens the profile when the app is installed; after a fresh install the student lands on the home screen, which is accepted for now (Decided: the web page tells them to tap the link again after installing). Telling paid-ad installs apart from coach-link installs is not built for now. AppsFlyer is planned for later, to add both iOS fresh-install support and install attribution | Decided |
| Deployment pipeline | GitLab CI/CD (the code now sits on GitHub) | GitHub Actions deploying to Cloud Run, since the code now sits on GitHub (Decided) | Decided |

### Google Cloud setup (Decided)

Run the backend on Cloud Run, the database on Cloud SQL, and drop Redis by moving jobs, cache and chat updates onto PostgreSQL. Only the database and one background worker run all the time; everything else is billed per use and scales with traffic.

| Part | Service | Why | Google list price (USD) |
| --- | --- | --- | --- |
| API, admin panel, student web app | Cloud Run service | Scales with traffic. Production keeps one instance always on; staging goes down to zero when idle (Decided, 7 Dec 2026) | Free each month: 180,000 vCPU-seconds, 360,000 GiB-seconds, 2 million requests. Then $0.000024 per vCPU-second and $0.40 per million requests ([Cloud Run pricing](https://cloud.google.com/run/pricing)) |
| Background jobs: charging lessons, payouts, reminders, calendar sync | Cloud Run worker pool | Always-on worker with no public URL; generally available since 14 Apr 2026 ([Classmethod](https://dev.classmethod.jp/articles/cloud-run-worker-pools-ga/)) | Google's example: 1 vCPU and 512 MiB for a month, $11.61 with the free tier, $16.83 without |
| Database | Cloud SQL for PostgreSQL | Managed backups; the machine can be resized later | Shared-core db-g1-small about $26 a month; dedicated about $30 per vCPU plus $5 per GiB of memory a month; SSD about $0.17 per GiB a month ([Bytebase](https://www.bytebase.com/blog/understanding-google-cloud-sql-pricing/), updated 22 Jul 2026) |
| Job queue, cache, chat updates | Solid Queue, Solid Cache, Solid Cable on the same PostgreSQL | Removes Redis | No extra service. Memorystore for Redis starts at 1 GiB at $0.049 per GiB-hour, about $36 a month ([Memorystore pricing](https://cloud.google.com/memorystore/docs/redis/pricing)) |
| Files | Cloud Storage | Replaces S3 | Not priced here |
| Push notifications | Firebase Cloud Messaging | Already used by the app | Not priced here |
| API keys and passwords | Secret Manager | Keeps keys out of the code | Not priced here |

Caveats:

- Cloud Run figures are Google's default list prices; Cloud SQL and Memorystore figures are for us-central1 (Iowa). Singapore (asia-southeast1) is a Tier 2 region and costs more. Confirm totals in the Google Cloud Pricing Calculator.
- Shared-core Cloud SQL machines are not covered by Google's SLA. Move to a dedicated machine as bookings grow.
- Solid Queue handles about 5,000 to 10,000 jobs a minute; above that, Sidekiq with Redis is the usual choice ([RubyLearning](https://rubylearning.com/blog/2026/03/19/rails-8-solid-stack-vs-redis-sidekiq-production)).
- Dropping Sidekiq means rewriting the code that edits Sidekiq's scheduled jobs directly, for example removing a lesson's payment jobs when it is cancelled.

## Roles and features

Forgotten password (Decided, 6 Dec 2026; built before the v1 import): a person with an email-and-password account can reset the password by email from the Sign in screen.

Email sending (Decided, 6 Dec 2026): Amazon SES, in the Singapore region (ap-southeast-1), for every email HiCoach sends (password reset codes, the 24-hour reminder, receipts). Rails sends through SES's SMTP interface. The hicoach.app domain is verified in SES with its DKIM records, and the account is moved out of SES's sandbox before launch. The SES SMTP username and password are kept in Secret Manager, never in the code.

Data retention: see `docs/data-retention.md` (draft, 6 Dec 2026, for Joshua to confirm with HiCoach's accountant or lawyer).

Linking Google sign-in to an existing account (Decided, 6 Dec 2026): when someone signs in with Google and an email-and-password account already has that email, the Google sign-in joins that account automatically only when Google vouches for the inbox: a gmail.com or googlemail.com address, or a Google Workspace account (Google's `hd` claim). For any other address HiCoach asks for that account's password once, then links Google to it; if that account has no password (it was made with Apple), it is not linked and the person signs in the way they did before.

v2 has four roles: student, coach, admin, and parent (Decided). One login can hold several roles: a coach can also book lessons as a student or as a parent, for example for their own child, on the same login (Decided, 5 Dec 2026). Parent accounts (Decided): a parent account manages one or more children. Children do not log in; everything is done from the parent's account. More than one parent can link to the same child. The parent's credits and card cover all their children's lessons, and every notification about a child goes to the parent. When two parents are linked to a child, the parent who books a lesson pays for it, with their own card and credits (Decided).

The features below are the ones Joshua has named for v2. Each links to its logic flow in the next sections.

| Feature | What it does | Label |
| --- | --- | --- |
| Location-based matching | Matches students and coaches by proximity | Stated policy |
| Smart scheduling | Splits coach availability into 1-hour blocks and fits the coach's travel time between lessons, prorating shortened slots | Stated policy |
| Distance surcharges | Coach sets extra charges by travel distance (Google Maps) from the coach's location to the lesson location, for example +$30 at 5 km and +$40 at 10 km | Decided |
| One-off lessons | Student books a lesson with a coach | Stated policy |
| Recurring lessons | A lesson repeats until cancelled | Stated policy |
| Lesson packages | Coach sells 10 or 20 lessons in bulk, hours set by the coach, optional discount. Coach sets credit expiry: default and recommended 52 weeks. Unused credits cannot be refunded | Stated policy / Decided |
| Charging after the lesson | Credits are reserved at booking; the card is checked at booking and any part not covered is held 6 days before the lesson. Every lesson is charged at its end time: credits with that coach first, then the card for the rest | Decided |
| Reschedule | Coaches and students can reschedule; the other side must accept | Decided |
| Coach-issued credit refunds | Coach refunds a lesson as credits, even after it has ended, within 2 weeks | Decided |
| Payment links | Coach creates a lesson or package and sends the link, for example by WhatsApp. The student responds in a web app, signing in with Google or Apple, with no mobile app needed | Decided |
| Class title and note | Students and coaches can give a class a custom title; a private coach note, a coach note for the student, and a student note for the coach | Decided |
| Google Calendar sync | Reads and writes coaches' and students' Google Calendars: adds confirmed lessons, deletes cancelled ones, blocks busy times | Decided |
| Chat with booking | Chat stays. Either side can start a booking in chat: the coach sends an interactive booking card, or the student opens the coach's booking screen | Decided |
| Verified badge | Marks verified coaches | Decided |
| Coach profile picture and showcase video | Each coach profile shows a profile picture and one showcase video, up to 60 seconds long, that students see when choosing a coach | Decided |
| Student web app | At hicoach.app/explore, in the style of Mindbody's explore page. It opens straight onto a selection of coaches, and anyone can browse and search without signing in. Clicking the search box shows sports: tennis at launch, and more as coaches add them. After picking a sport, students can narrow the results with v1's six coach tags: Balls Provided, Kid-Friendly, Trial Class, Group Lessons, Court Provided, Court Booking Required (coaches tag themselves). Students can book and pay for lessons and buy packages on the web, the same as in the mobile app, signing in with Google or Apple when they book or pay. Payment links open here too, straight onto the booking confirmation page with that coach, one click from paying and confirming. | Decided |
| Coach in the browser | The coach app is built for the browser first, then for Android and iOS (Joshua, 7 Dec 2026; this replaces "at launch, coaches use the mobile app only" of 5 Dec). It is the same app, from the same code, and opens in any browser on a phone or a computer. On a computer the coach gets a layout made for computers (Joshua, 7 Dec 2026, replacing "keeps the phone layout, centred"): on a window at least 1024 px wide, the bottom tabs become a dark menu down the left side (Home, Schedule with its request count, Students, Messages, Wallet, and Invite at the bottom); Home shows today's lessons and the month's money side by side; Schedule shows the calendar beside the week's lessons; other screens (a lesson, a holiday, forms) open beside the menu at about a phone's width, which suits forms. Narrower windows (phones, small tablets) keep the phone layout. Sign-in stays the phone layout, centred. Until Google and Apple sign-in are set up for the browser, coaches sign in there with email and password (Recommended; Google and Apple follow as their own piece of work). Push notifications in the browser come with the notifications slice; on an iPhone the browser only shows them once the coach has added HiCoach to the home screen (Apple's rule) | Decided |
| Coach welcome screen | The first screen a signed-out coach sees (sign-in) is all Ink (Joshua, 7 Dec 2026: the old screen "is not engaging at all"). Its top half is a court of diagonal bands with a tennis ball in a rally that plays for about 5 seconds and then comes to rest (Joshua, 9 Dec 2026, replacing the looping rally of 7 Dec: the design rules he adopted that day say anything moving longer than 5 seconds needs a way to stop). How it ends (Recommended, built 9 Dec 2026): two shots cross the court, then a winner that is not returned: it bounces lower and lower and the ball stops on the ground near the right-hand edge, clear of the words even on the narrowest phones, all within 5 seconds. It plays once each time the welcome screen is opened, and not again when the coach comes back from the email sign-in form. The top half also carries the words "Your lessons. Your business. Full control." with "Book more lessons, get paid for every one, and grow what you earn." (Joshua asked for wording about running the business, and for coaches to feel they will make more money). No video and no photo of a coach (Joshua, 7 Dec 2026, replacing the looping coach video decided the same day). The ball holds still when the phone or browser has motion turned off. The sign-in buttons are unchanged | Decided |
| Multiple sports | HiCoach covers more than tennis. A coach can teach several sports, each with its own hourly rate and its own packages. Coaches can add a new sport, which then appears in search. Credits are held per coach and per sport: credits from a tennis package are used only for tennis with that coach. | Decided |
| Coach insights | Earnings, cancellations and weather stops, month by month; a holiday outlook calendar showing when students will be away and the income lost | Decided |
| Cancellation policy and penalty points | Each coach sets the student cancellation window; 24-hour rule for coach cancellations; a coach with 5 or more penalty points is hidden from search until they have fewer (Decided, 9 Dec 2026) | Stated policy |
| Coach no-show | If the student cancels because the coach did not show up, once the coach confirms, the authorisation is cancelled and the card is not charged | Decided |
| Weather protection | Bad weather (rain, haze and the like) before or during a lesson is handled with credits; time played is rounded to the coach's chosen step (default 15 minutes). Coach or student can report weather; a student's report needs the coach's approval | Stated policy / Decided |
| Card and PayNow payments | Students pay by card, earning card points, or with Apple Pay or Google Pay wherever they pay (Decided, 4 Dec 2026). PayNow is offered for package purchases only | Stated policy / Decided |
| Coach earnings and payouts | Coaches are paid on time and can track their earnings | Stated policy |
| Disputes | No GPS or in-app check-in; HiCoach mediates disputes on evidence | Stated policy |

Removed in v2: Hot Slots (Decided).

Invited students (Decided, 4 Dec 2026): coaches bring students mainly by invitation (their booking page, a lesson link or a package link, shared on WhatsApp), with discovery on HiCoach second. A student who joins through a coach's invitation is not shown other coaches; they can still reach "Find a coach" if they look for it. The app is built around recurring lessons with the same coach.

Kept from the current app (Decided): reviews and ratings, favourite coaches, promo codes and promotion banners (see Promo codes), and the web admin panel with its dispute log. The admin panel also lets HiCoach read student–coach chats, so it can prompt coaches who stop replying (Decided). The privacy policy says so, so users know HiCoach staff can read chats (Decided).

## Fees and payments

HiCoach charges 3.4% + $1 on every money transaction in the app, taken out of the coach's payout (Decided). Students pay the coach's listed price.

Fee rules:

- A money transaction is any card or PayNow payment: the money part of a lesson charge (including any distance surcharge paid in money), a package purchase, or a payment through a payment link (Decided).
- A lesson paid fully with credits moves no money, so it carries no fee. The fee was already taken when the package was bought.
- When credits cover only part of a lesson, the fee applies to the card part only.
- When a coach refunds a lesson as credits, HiCoach's fee is not returned (Decided).
- All amounts, including the $1, are in SGD, and all lesson times are Singapore time (Decided).
- Minimum charge (Decided, 5 Dec 2026): any money charge is at least S$1.04. A charge that works out below S$1.04 is raised to S$1.04, so the fee never comes to more than the payment.
- Coach prices (Decided, 6 Dec 2026; refined the same day): a coach can't set an hourly rate or a package price under S$1.04. HiCoach doesn't otherwise control prices: a lesson whose price works out under S$1.04 (for example 30 minutes at a low hourly rate) can be booked, and the minimum charge applies when it is paid. The minimum stays S$1.04 even though, with the fee rounded up, a S$1.04 charge is all fee and the coach receives S$0 (Decided, 6 Dec 2026).
- Telling people about the minimum charge (Decided, 6 Dec 2026), only when it applies: the person paying sees that they are charged S$1.04 because HiCoach has a minimum charge; a coach who sets up a lesson whose price is under S$1.04 is told the student will be charged S$1.04.
- Nothing to pay (Decided, 5 Dec 2026): when the amount due is S$0, for example after a 100% promo code, no payment goes through Airwallex and no fee is taken. The booking or purchase is confirmed straight away.

Worked examples, at an illustrative rate of $100 an hour:

| Transaction | Student pays | Fee (3.4% + $1) | Coach receives from this payment |
| --- | --- | --- | --- |
| One lesson, no credits, charged to card | $100.00 | $4.40 | $95.60 |
| One lesson, 0.5 credit left: credit first, card for the rest | 0.5 credit + $50.00 | $2.70 | $47.30 |
| One lesson with a $30 distance surcharge, charged to card | $130.00 | $5.42 | $124.58 |
| 10-lesson package, no discount | $1,000.00 | $35.00 | $965.00 |
| Lesson paid fully with credits | 1 credit | $0 | Nothing new; paid at package purchase |

Payment provider:

- v2 uses Airwallex instead of Stripe Connect (Decided).
- All payments go into HiCoach's own Airwallex business account, and HiCoach pays coaches out from it (Decided, 7 Dec 2026; replaces the 4 Dec setup where Airwallex held each coach's money). Airwallex (Neil) said on 7 Dec 2026 that it no longer supports connected accounts for coaches: HiCoach onboards as one business and pays coaches out from Airwallex, or moves money to its own bank and pays them from there. See Payouts and earnings.
- Lessons not covered by credits are paid by card: checked at booking, held 6 days before the lesson, charged at its end time (Decided; see Charging and credits).
- PayNow is offered for package purchases only (Decided). Airwallex's PayNow is a QR code generated for each payment, which the student pays themselves ([Airwallex PayNow docs](https://www.airwallex.com/docs/payments/payment-methods/apac/paynow)), so it cannot be charged automatically after a lesson.
- PayNow package money lands in HiCoach's account like card money and is paid out to coaches the same way (Decided; since 7 Dec 2026 there is no per-coach split, so the 30 Nov question about PayNow and Airwallex's split-and-payout flow no longer applies). Airwallex also confirmed card migration, charging imported cards after lessons, Apple Pay and Google Pay holds, and the zero-amount card check (same reply).
- Current app: students' saved cards are stored as Stripe payment-method IDs, and coaches are Stripe Express connected accounts. Neither works with Airwallex directly: students' saved cards can move through a Stripe export (see Data migration), and coaches give HiCoach their bank account for payouts (see Payouts and earnings).
- Payouts run on Sundays: a coach withdraws from their wallet in the app and is paid out on the next Sunday (Decided, 4 Dec 2026; replaces the current app's automatic weekly payout).
- The current app's fee is an admin setting, default 7%, calculated as a percentage only. v2 needs a percentage plus a fixed amount.

## Logic flows

Every lesson, one-off or recurring, follows the same path: booked, confirmed and added to calendars, taught, charged after it ends (credits first, then card), then paid out to the coach. The rules below fill in each step.

&#91;embedded content: lesson path · credits checked at charge time\]

Every change to a confirmed lesson updates both the coach's and the student's Google Calendar.

### Booking a lesson

1. Student finds a coach by location (Stated policy).
2. Student picks one or more 1-hour slots. Times that clash with the coach's Google Calendar are blocked, and the booking page shows the student which slots don't clash with their own Google Calendar (Decided).
3. A lesson can also be booked from chat (Decided), or created by the coach and sent as a payment link (Decided).
4. The coach must accept or decline at least 1 hour before the lesson starts. There is no 24-hour expiry. Until the coach answers, the app keeps notifying them and shows an alarm-style pop-up that goes away when they answer, snooze or close it (Decided; closing added by Joshua, 9 Dec 2026).
5. On confirmation, the lesson is added to the coach's and the student's Google Calendar (Decided).
6. The lesson takes place. There is no GPS or in-app check-in (Stated policy).
7. Credits are reserved at booking; the card is checked at booking and any part credits don't cover is held 6 days before the lesson. If the hold fails, the lesson is cancelled immediately. The lesson counts as completed at its end time and is charged then (Decided; see Charging and credits).
8. The coach is paid out (see Payouts and earnings).

Class title and notes (Decided): students and coaches can both give a class a custom title in place of the default, and the title shows in calendar events. Each class has three notes: the coach's private note, a coach note the student can see, and a student note the coach can see. A lesson with no coach note of its own yet shows the note from the student's previous lesson, labelled as a previous note (Decided, 8 Dec 2026; see Coach Home, lesson cards and earnings data, 8 Dec 2026).

Unanswered and short-notice bookings:

- A student can ask for several lessons in one go. The coach accepts or declines each lesson separately, so they can take some and decline others (Decided, 5 Dec 2026).
- If the coach has not answered 1 hour before the lesson, the booking is cancelled automatically. Any card hold is released, reserved credits go back, and the student is shown the coach's other open slots. The coach gets no penalty point (Decided).
- A request the coach hasn't answered yet (a booking or a reschedule) does not block its time: the slot stays open to other students until the coach accepts (Decided, 5 Dec 2026).
- Two students can request the same time while the coach hasn't answered (Decided, 5 Dec 2026). The coach sees a note on each request ("Priya also asked for this time") and chooses; the coach is not forced to take the first. When the coach accepts one, every other pending request for that time is declined automatically: that student is told straight away and shown the coach's other open times, their card hold is released or reserved credits go back, and they get no penalty point. The request screen tells the student up front: the coach hasn't confirmed yet, and if someone else is confirmed first they will be told and can pick another time.
- Every class card has a Reschedule button. The student picks a new slot in place of the current one, and the coach must confirm or decline it again (Decided).
- For a lesson the coach creates, through a payment link or a booking card in chat, the student is the one who accepts. If the student has credits, accepting reserves them and no payment is taken; the credits are deducted at the lesson's end time (Decided). A lesson link does not block its time: other students can still book that time while the link waits (Decided, 5 Dec 2026). The link stays open until the lesson's end time and closes then if the student hasn't accepted (Decided, 5 Dec 2026; replaces the earlier 1-hour automatic cancellation for coach-created lessons). If the coach accepts another student's booking for that time while the link waits, the link closes and the student is told the time is gone and shown the coach's other open times, the same as a second request for one time (Decided, 5 Dec 2026).
- Short-notice bookings stay on the app (Decided): a student can book any open slot, even one starting within the hour. For a booking made less than 1 hour before the lesson, the coach has until the start time to accept, and the alarm pop-up appears at once. If there is still no answer at the start time, the booking is cancelled automatically, the same way. The card is held at booking, as for any lesson less than 6 days away. Each coach can set a minimum booking notice if they don't want last-minute requests; the default is none.

Notifications (Decided): only at critical times.

- Things waiting on someone's answer (booking requests, coach-created lessons waiting for the student, reschedule requests, students' weather reports) follow this schedule:
  - At once: a push notification. For the coach, the alarm-style pop-up also shows every time they open the app until they answer. Snooze hides it for 30 minutes. In the phone app the alarm must also appear when the app isn't open, the way the phone's own alarm does (Decided, Joshua, 9 Dec 2026). The web app can't do that: there it shows only while the coach has it open.
  - Then a reminder every 4 hours between 8am and 10pm Singapore time, plus reminders 24 hours and 3 hours before the lesson. No reminder goes by email (Decided, Joshua, 9 Dec 2026; this replaces "the 24-hour reminder also goes by email").
  - In the last 3 hours before the lesson: a reminder every 30 minutes, ignoring quiet hours.
  - Weather reports, which are made close to the lesson: a reminder every 10 minutes until the coach answers or the lesson ends.
- Lesson reminder for students: a normal notification a day before the coach's cancellation window closes, saying the lesson is coming up and to cancel in the app if they can't make it. With a 1-day window, it arrives 2 days before the lesson.
- Daily briefing for coaches: an alarm-style screen listing tomorrow's classes, dismissed with a swipe. Sent at 8pm the evening before (Decided). Phone app only: the web app has no daily briefing, because it can't show an alarm (Decided, Joshua, 9 Dec 2026).
- Channels (Decided, Joshua, 9 Dec 2026; this replaces "push, in-app and email"): push from the phone app, and in-app. Email is used for password changes and for the few urgent reminders below; no other reminder or notice is emailed, so inboxes aren't filled. The web app sends no push of its own (no browser notifications); coaches are encouraged to download the phone app instead. No WhatsApp at launch, since its business messages cost money for each message.
- Urgent reminders by email (Decided, Joshua, 9 Dec 2026): students use the website first, with no app installed, and the website sends no push, so the reminders a student loses a lesson without are emailed. Every such email comes with a button, "I no longer want to receive reminders". Details chosen while building it (Recommended), for Joshua to change:
  - Which ones: the bank wants to approve a payment by a time ("Approve it by Mon 14 Dec, 10:00 am, or the lesson is cancelled."), a payment couldn't be held so the lesson is cancelled, and a lesson that went ahead isn't paid for. Nothing else is emailed: not the routine lesson reminder, and not notices that only tell.
  - Who: only the person paying (the parent, for a child's lesson). Coaches get no reminder emails. Once the phone app sends push, a person with the app can be left out.
  - One button, worded "I no longer want to receive reminders" (Decided, Joshua, 9 Dec 2026: one button, not two). It opens a page that asks once more and says what stopping means ("a lesson can be cancelled without you hearing about it"), with the same button; pressing it stops every reminder email to that person. Opening the page stops nothing, because mail apps open links to check them. The page needs no sign-in and offers "Turn reminders back on". A mail app's own "unsubscribe" button does the same.
  - Password emails are not reminders and can't be stopped.
  - The email is short: "Hi Marcus,", what happened, one button ("Approve the payment", "Check your card" or "Pay now"), and the stop link. It is sent from "HiCoach <no-reply@hicoach.app>" through Amazon SES, once Joshua has done the set-up in `docs/deploy/staging.md`, step 10; until then no email is sent.
  - Still to settle: the line "The student gets a push notification and email at once, then daily" under the move from v1 ("Add your card to keep your lesson") is not built, and a daily repeat is not part of this.
- The alarm-style pop-up inside the app (Recommended details, 9 Dec 2026). Built for the coach app in the browser and on the phone while it is open:
  - It covers the whole app when the coach opens it and anything waits on their answer (a booking request, a weekly request, a student's reschedule request). It lists each one with Accept and Decline, under "3 requests are waiting for your answer".
  - It goes away when every request is answered or the coach taps "Snooze for 30 minutes". The snooze is kept on the server, so it holds on every device and after the page is loaded again. Snoozing hides new requests too until the 30 minutes are over.
  - The coach can also close it without answering (Decided, Joshua, 9 Dec 2026: "there needs to be a way to click out of this screen if I don't want to answer now"). How it closes, and when it comes back (Recommended): a cross at its top right, a tap on the dimmed app beside it, or Escape on a computer. Closing is kept on that device only and sends nothing to the server. The pop-up comes back when a request that wasn't in it arrives, or when the coach opens the app again (on the web, when its tab or window comes back to the front, or the page is loaded again). The requests still wait under the Schedule tab, and the reminders still come.
  - While the app is open it checks again every minute and whenever the coach comes back to it, so a request that arrives meanwhile brings the pop-up up without any push.
  - Not built yet: the alarm when the app is closed, the reminder schedule, push, the daily briefing and the settings screen. They need the phone app's builds.

### Smart scheduling with travel time (Stated policy)

The coach's availability is split into 1-hour blocks. The coach sets a travel time, and the app leaves that gap after each booked lesson. The default travel time is 0 minutes (Decided). A slot shortened by travel time is priced pro rata from the hourly rate. Busy times in the coach's Google Calendar are also blocked (Decided).

Example with 15 minutes of travel time:

1. A student books 1pm to 2pm. The next open slot becomes 2:15pm to 3pm.
2. Another student books 3pm to 4pm. The 2:15pm slot shrinks to 2:15pm to 2:45pm, and the next open slot becomes 4:15pm to 5pm.

Current app: travel time options are 5, 10, 15, 20, 25 or 30 minutes.

How it works in v2 (built 11 Dec 2026; Joshua approved the shortest time and the pro rata price, the rest is Recommended):

- The gap is kept both before and after every booked lesson, group class and weekly time, as in the example. A busy time in the coach's Google Calendar has no gap around it.
- The booking page marks a shortened time with its length ("2:15 pm, 45 min") and says why once: "Times marked in minutes are shorter, because Daniel travels between lessons. You pay only for the minutes."
- The shortest time offered is 30 minutes. Less than that between two gaps isn't offered.
- If a shown time has become shorter by the time the student asks for it, nothing is booked and the student is asked to pick another.
- A student who moves a lesson, or picks another time for a skipped week, keeps the lesson's length and sees only times that leave the gap. The lesson being moved leaves no gap of its own.
- The coach's own choices (moving a lesson, lesson links, accepting a request) ignore the gap: a coach may put lessons back to back.

### Distance surcharges (Decided)

- The coach sets extra charges by distance, for example +$30 at 5 km and +$40 at 10 km (Decided). Each coach sets their own tiers. A tier applies from its distance up to the next tier: in that example nothing under 5 km, $30 from 5 km up to 10 km, and $40 from 10 km (Decided, 5 Dec 2026).
- Distance is travel distance from Google Maps, measured from the coach's location to the lesson location (Decided).
- The surcharge is added to the lesson price, once per visit: one surcharge for each trip, however many hours the lesson runs. Each lesson in a recurring series is a separate trip (Decided).
- Always paid by card, even when credits cover the lesson, so a student needs a saved card for these lessons even if they bought their package with PayNow (Decided). The fee applies to it.
- The coach decides whether the surcharge is still charged when no trip happens, such as a weather cancellation or a late cancellation by the student. The app shows the coach's choice clearly at booking (Decided). An early cancellation charges nothing, the surcharge included (Decided: confirmed by Joshua, 7 Dec 2026).
- The surcharge is not returned when a lesson is refunded as credits (Decided).
- The surcharge is not fixed at booking: it changes with the location if the location changes (Decided). The coach's tiers are fixed at booking, though: if the coach changes them later, lessons already booked keep the tiers they were booked with (Decided, 5 Dec 2026). Airwallex cannot charge more than was held, so when the location changes, the app recalculates the surcharge, shows it to the student, and replaces the hold with one for the new amount (Decided).
- Courts: students usually book the court; sometimes the coach books it (Decided). Each booking records the lesson location and who booked the court (Decided).
- Current app: locations are stored with latitude and longitude, and coach search already filters by radius.

Built on 9 Dec 2026 for lessons whose place the coach picks (Joshua's go-ahead of that day). Details settled while building (Recommended):

- Which distance: the driving distance of the route Google Maps suggests, one way, from where the coach's trips start to the lesson's place, without live traffic, so the same two places always give the same charge.
- A tier is reached at its exact distance: 5.0 km reaches a 5 km tier and 4.9 km doesn't. Nothing is rounded.
- What is kept: Google's terms allow its content to be stored only where they say so, and they don't say so for a distance (Routes API policies, read 9 Dec 2026). So a lesson keeps the charge and the distance that charge starts at ("5 km or more"), not Google's distance. Google's answer is remembered for 10 minutes only, so the New lesson form and the save that follows ask once.
- Where it applies now: a lesson or weekly lesson the coach makes on New lesson with a place picked from the suggestions, and a lesson whose place the coach changes in "Edit details". A weekly lesson has the charge on every week, as each week is a trip. Since 9 Dec 2026 it also applies to a place the student picks on a lesson link or on the coach's booking page (see the two blocks below).
- Where it doesn't: group classes have none. Lessons booked before this was built have none.
- No charge when there is nothing to measure: the coach has set no tiers, where their trips start isn't picked from the suggestions, or the place was only typed. Settings and the New lesson form say which.
- When Google can't measure the distance: a new lesson is made with no distance charge, and the form says so before the link is sent ("Try again in a minute to include it"), just as a place can be typed while place search is down. A change of place on a lesson already made is refused until the distance can be measured, so a charge is never dropped or missed by accident.
- The coach's choice for a lesson with no trip is fixed at booking, with the tiers.
- What the student sees: the lesson link page gives the total as the price and says under it how much is the lesson and how much the distance charge, why, and whether it is still charged when no trip happens. The student's lesson page has a "Distance charge" row.
- What the coach sees: the price on New lesson includes it, with a line saying so or saying why there is none; the lesson's screen has a "Distance charge" row; the money line on lesson cards and Home's booked money include it.
- When the place changes: the charge is worked out again from the tiers the lesson was booked with, measured from where the coach's trips start at that moment. Whoever pays is told (recorded now, sent when notifications are built). A hold that no longer covers the lesson is replaced by the holds check that already runs every 5 minutes; a hold that is larger stays, and less is charged.
- A lesson that credit covers in full still needs a card for the distance charge.
- A place the student chooses on a lesson link (built 9 Dec 2026; details settled while building, Recommended):
  - While place search works, the link page has a search box where the typed place used to be. From the third letter Google's suggestions show under it, for Singapore only, with "Google Maps" under them. The student picks one; a place that is only typed isn't accepted, as decided on 8 Dec 2026.
  - Picking saves the place on the lesson at once, before the student confirms, and works out the coach's distance charge for it with the tiers the link was made with. The page then shows the place with its address, the price with the charge, and under it the same sentence as for a place the coach picked. "Change" searches again, and the newest pick replaces the place and its charge.
  - Nothing is confirmed, and nothing is held on a card, until the student confirms. The hold is then for the price with the charge.
  - Before a place is picked, the page says when the coach charges: "Daniel adds a distance charge for a place 5 km or more away. You'll see the price before you confirm."
  - New lesson tells the coach, for "Leave it to the student": "Your distance charge is added if the place the student picks is far enough."
  - The student can add the optional "Court or meeting point" line (up to 60 characters).
  - When Google can't measure the distance to the place picked, the place isn't taken and the page asks the student to pick it again in a minute. This is stricter than New lesson, where the coach can choose to send the link without the charge: a student should never be able to leave the coach's charge out.
  - While place search isn't working, the student types the place as before, and it has no charge.
  - The coach sees the place and its charge on the waiting lesson as soon as it is picked.
  - A suggestion's name and Google's id for it travel together and signed, so a far place can't be sent under a near place's id. What the student types to search goes in the body of the request and is left out of the server's logs, because it can be a home address.
- A place the student gives on the coach's booking page (built 9 Dec 2026; details settled while building, Recommended):
  - The place stays optional. Left empty, it is agreed with the coach as before, and the charge is set when the coach then puts the place in with "Edit details" (the student is told, as for any change of place).
  - While place search works, "Where?" is a search box with Google's suggestions, as on a lesson link. Text that is typed but not picked isn't a place: the form says "Pick the place from the suggestions, or leave the box empty." and doesn't send.
  - Picking a place shows its address and what the coach charges for it, before asking: "Daniel adds a S$30 distance charge to each lesson here, because the place is 5 km or more from where Daniel's trips start. It isn't charged if the lesson is cancelled.", or "No distance charge for this place." Nothing is said when the coach charges for no place. Nothing is saved by picking.
  - Before a place is picked, the form says when the coach charges: "Daniel adds a distance charge for a place 5 km or more away. It shows here when you pick the place."
  - Asking saves the place and the charge on every lesson asked for, or on a weekly request and each of its lessons once the coach accepts. A hold placed at asking is for the price with the charge.
  - If the coach's charge for the place has gone up between the page showing it and the student asking, nothing is asked: "Daniel's distance charge for this place is now S$40 a lesson. Pick the place again to see it, then ask." A charge that has gone down is simply taken.
  - When Google can't measure the distance the place isn't taken, as on a lesson link. While place search isn't working the place is typed as before and has no charge.
  - The student can add the optional "Court or meeting point" line (up to 60 characters).

### Charging and credits (Decided)

1. One credit is worth 1 hour of lessons (Decided). A 45-minute slot uses 0.75 credit; a 2-hour lesson uses 2.
2. At booking, the student's available credits with that coach are reserved for the lesson. Available credits go down by the credits the lesson needs and never below 0 (Decided).
3. Any part the reserved credits don't cover goes on the card. If credits cover the whole lesson, the card is not held (Decided).
4. The card is checked at booking without holding any money, so a bad card is caught straight away. The amount is held 6 days before the lesson; a lesson booked closer than that is held at booking (Decided).
5. If the hold fails, the lesson is cancelled immediately (Decided). No lesson goes ahead without its money held, so a charge at the end can't be declined (Decided, 8 Dec 2026): a lesson that still has no hold 24 hours before it starts is cancelled as a failed hold, whatever the reason.
6. The lesson counts as completed at its end time. The app decides then whether to deduct credits or charge the card: the reserved credits, then credits the student bought after booking, then the card for the rest (Decided).
7. Reports that change the charge, such as a coach no-show or weather, must be made before the lesson's end time (Decided). After that, a disagreement goes through the contest window (see Reports and contests).
8. A student who does not turn up is charged in full (Stated policy, re-confirmed as Decided).
9. Credits belong to the login that pays: the adult student, or the parent who bought them. They are held per coach and per sport. With two parents, each parent's credits are separate and only used when that parent books (Decided, 5 Dec 2026).
10. When a payer has several batches of credits with a coach, the batch expiring soonest is used first (Decided, 5 Dec 2026).
11. Coach settings are fixed at booking, like the rate: if a coach changes their cancellation window, weather step or distance tiers, lessons already booked keep the settings they were booked with (Decided, 5 Dec 2026).
9. The card part is a money transaction, so the fee applies.

Example: a student with 1 credit books two one-hour lessons. The first reserves the credit, leaving 0 available. The second goes on the card.

This applies to every lesson, one-off or recurring.

Hold timing (Decided): Airwallex holds on most cards last 7 days, so the hold is placed 6 days before the lesson rather than at booking, and the card check at booking holds no money. Airwallex confirmed that a zero-amount card check is supported and reserves no money; it does not guarantee a later payment is approved (reply of 30 Nov 2026).

What happens to the held amount (Decided):

| Situation | Card | Student gets |
| --- | --- | --- |
| Lesson completed | Charged for the part credits don't cover | Nothing extra |
| Weather cancellation | Charged | The lesson's length as credit to book with that coach again |
| Weather stops the lesson | Charged in full | Credit for the time not played |
| Coach cancels, unless for weather or at the student's request | Hold released; not charged | Nothing to pay |
| Coach cancels at the student's request | As if the student had cancelled at that moment | See the two rows below |
| Coach does not show up and the student cancels for that reason | Hold released; not charged | Reserved credits returned; no penalty point for the coach |
| Student cancels before the coach's cancellation window closes | Hold released; not charged (Decided, 7 Dec 2026) | Reserved credits returned with their original expiry; no new credit |
| Student cancels inside the window | Charged in full, at the moment of cancellation | Nothing, unless the coach waives it |

Reserved credits that expire before the lesson are still used for it (Decided). A lesson the student cancels inside the coach's cancellation window is charged at the moment of cancellation (Decided); one cancelled before the window closes is not charged (Decided, 7 Dec 2026).

Build notes from Airwallex's docs ([Place a hold on a payment method](https://www.airwallex.com/docs/payments/payment-operations/manage-payments/place-a-hold-on-a-payment-method)):

- Most card schemes allow a hold of 7 days. Placing the hold 6 days before the lesson keeps the charge at the lesson's end inside that window.
- Visa and Mastercard allow up to 30 days with a pre-authorisation, at higher scheme fees. Visa's 30 days are reserved for cruise, lodging and vehicle rental businesses.
- Issuers may expire a hold early. A late capture can still succeed but may cost more or raise chargeback risk.
- Airwallex can charge less than the amount held, never more. The hold must include any distance surcharge.
- Payments made through Airwallex's own Payment Links product cannot be held. HiCoach's lesson links need their own checkout in the web app.

Current app, for reference: credits are deducted at booking. Cards are authorised about 23.5 hours before the lesson and captured 30 minutes after it starts. One credit equals one hour.

### Lesson packages

- A package is a number of hours of one sport (Decided by Joshua, 9 Dec 2026; replaces "packages of 10 or 20 lessons"): the coach picks 5, 10 or 20 hours or types another number from 2 to 100, and the credit can be spent on lessons of any length. One credit is 1 hour (Decided).
- A package discount is optional and set by the coach (Stated policy).
- The coach sets how long credits last. The default and recommended expiry is 52 weeks (Decided).
- Every credit's expiry runs from the date it was added to the student's account: bought in a package, or given back after a weather cancellation or stop, a waiver or a coach refund (Decided). An early cancellation gives no new credit since 7 Dec 2026: it is free, and reserved credits simply go back.
- A credit given back after a credit-paid lesson is cancelled keeps its original expiry date (Decided).
- HiCoach's staff can extend a credit's expiry from the student's page in the admin panel (Decided, Joshua, 9 Dec 2026). Each batch of credit is extended on its own, for example "10 h package bought Sat 3 Jan: 2 h left, expires Sun 31 Jan", with a typed reason that is kept with who did it and when. The new date is any day after the current one and at most a year from today. Only credit that hasn't expired can be extended, up to and including its last day: once a "Paid per lesson" package's credit has expired, the coach has been paid for it, and bringing it back would pay the coach twice. No money moves. The student is told ("HiCoach extended your tennis credit with Daniel Reyes to Sun 28 Feb."); the coach isn't, and sees the new date on the lesson screen as usual.
- Unused credits cannot be refunded (Decided).
- A package can be bought through a payment link (Decided).
- Buying a package is a money transaction, so the fee applies (Decided).
- When the coach receives package money: see Payouts and earnings.

### Recurring lessons

- A recurring lesson repeats until cancelled. There is no fixed number of weeks (Stated policy).
- The coach accepts the series once, not each lesson (Decided).
- The student can cancel the series at any time, with no notice period, and gets a notification (Stated policy). Lessons the series created are not charged when the series is cancelled (Decided).
- There is no discount for recurring lessons (Stated policy).
- Each lesson is charged at its end time, credits first (Decided).
- If a lesson's card hold fails, that lesson is cancelled. After 3 failed holds the series is cancelled (Decided).
- Prices: the rate is fixed at booking. Students are notified of any price rise, for one-off and recurring lessons alike. When raising a price, the coach chooses whether it also applies to all their recurring classes, to specific ones, or to none. A rise applies only to lessons not yet held (Decided). The same choice applies to a price drop, and lessons booked one-off keep their price either way (Decided, 8 Dec 2026; see "Coach set-up, 7 Dec 2026").
- Holiday periods (Decided): the student sets the dates they are away. No lessons are created in that period, lessons already created in it are cancelled, and the coach's slots for those weeks are freed. A student's own holiday covers their lessons with every coach (Decided, 5 Dec 2026).
- A coach can also set a holiday period for one student (Decided, 5 Dec 2026), for example when the student tells the coach they will be away. It cancels only that student's lessons with that coach in the period; the student's lessons with other coaches are not affected. They count as the student's cancellations, because the student is the one away (Decided, 5 Dec 2026): they follow the student holiday rules, so lessons outside the cancellation window are cancelled free, lessons already inside it keep the late-cancellation charge unless the coach waives it, and the coach gets no penalty point. The student is notified of the dates the coach set.
- Once a recurring class is accepted, its details stay fixed until someone changes them. Any change to one lesson in a series (time, location, price, title, notes or cancellation) brings up a pop-up asking whether it applies to this lesson only or to all later lessons, as Apple Calendar does for repeating events (Decided).
- How far ahead lessons are created (Decided): 4 weeks, on a rolling basis. Students and coaches see a month ahead, enough to plan holidays, and a weekly series reserves at most 4 credits at a time.
- Current app: lessons repeat weekly and each is created 14 days ahead. The series is cancelled after 3 failed payments.

Coach holidays (Decided, 5 Dec 2026): a coach can set a holiday period too. Every lesson in it is cancelled; the students are notified with the dates and when their lessons resume, and recurring series resume after the period. Coach-cancelled lessons are not charged (holds released, reserved credits returned). The coach's usual 24-hour rule applies (Decided, 5 Dec 2026): a holiday set less than 24 hours before a lesson gives the coach a penalty point for each such lesson (Decided, 5 Dec 2026), and the student a full refund in credit: the credits reserved for that lesson go back. The student never gets money back in this case. A lesson the student was paying by card has its hold released and is never charged, and that student gets no credit (Decided, 5 Dec 2026).

Waiving a late cancellation (Decided, 5 Dec 2026): a coach can make an exception for a student who cancels inside the coach's cancellation window, waiving the late-cancellation rule. The student stays charged and gets the lesson back as credits (Decided, 5 Dec 2026; "as if they had cancelled in time" removed on 7 Dec 2026, because cancelling in time is now free and gives no credit).

Series cancellations and holidays (Decided): a lesson already inside the coach's cancellation window keeps the normal cancellation rules, even when it is cancelled through a series cancellation or a holiday. This stops either being used to avoid a late-cancellation charge. Lessons outside the window are cancelled free.

### Rescheduling (Decided)

- Every lesson keeps track of whether it was rescheduled: its original start time, how many times it has moved, and the reschedule requests behind each move (Decided, 5 Dec 2026).
1. The coach or the student proposes a new time for an existing booking. Students use the Reschedule button on the class card (Decided).
2. The other side must accept. The coach can accept or decline a student's request on the Requests tab or on the lesson's details, opened from the Schedule or Home (Decided, 8 Dec 2026). When the student offered several times, the coach picks one first.
3. There is no cutoff time. While there is no reply, the app keeps sending reminders to the side that must respond.
4. If the lesson time arrives with no reply, the lesson goes ahead at the original time. A declined request also leaves the original lesson in place.
5. A reschedule never counts as a late cancellation, whenever it is made: students can reschedule without any penalty (Decided). The coach must still accept.
6. For a recurring lesson, a pop-up asks whether the change applies to this lesson only or to every lesson in the series.
7. Once accepted, the lesson moves in both Google Calendars.
8. Reserved credits and the card hold move with the lesson. The hold is adjusted to the new time under the hold rules.

Decided: a new slot follows the same short-notice rules as a new booking, including the coach's minimum notice if set. Decided: the 1-hour auto-cancel covers new bookings only; a reschedule request with no reply leaves the confirmed lesson in place, as rule 4 says.

Reminders follow the same reminder schedule as booking requests (Decided; see Booking a lesson). Current app: only the student or an admin can reschedule.

### Cancellations

Student cancels:

- Each coach sets their own cancellation window: how many hours before the lesson a student must cancel for a full refund, or a time the night before. The default is 24 hours (Decided). The choices are in Coach set-up, 7 Dec 2026, below.
- Cancelling before the coach's window closes is free (Decided, 7 Dec 2026; replaces "a student who cancels, even in advance, is still charged"): any hold is released, nothing is taken from the card, and credits reserved for the lesson go back to the student with their original expiry. No new credit is given, the coach receives nothing for that lesson, and HiCoach takes no fee.
- Cancelling inside the window: the student is charged in full, at the moment of cancellation, and gets no credit back unless the coach waives it (Decided).
- Cancelling inside the window: the coach receives 100% of their rate (Stated policy), minus the fee for any money paid.

Example with the default 24-hour window: a student who cancels 1 hour before the lesson is charged at that moment. The coach receives 100% of their rate, minus the fee on any card payment, and the student gets no credits back. A weather cancellation follows the weather rules instead.

Coach cancels:

- When a coach cancels, the student's hold is released and the card is not charged, unless the reason is weather or the student asked to cancel (Decided). When the student asked, the lesson is treated as the student's own cancellation at that moment: free before the coach's window closes, charged in full inside it (Decided, 7 Dec 2026).
- The coach's reasons for cancelling a lesson (Decided, Joshua, 9 Dec 2026, replacing "Weather, The student asked, Other with a typed reason"): "Weather", "The student asked to cancel" and "I'm not able to make it". The last two each take an optional why, for HiCoach's figures. The student asked: "Can't make it anymore", "Family emergency" or "Feeling unwell". I'm not able to make it: "Sick", "Family emergency" or "No longer able to make it". (Recommended:) "I'm not able to make it" keeps Other's rules: the student isn't charged, and the coach gets a penalty point less than 24 hours before the lesson, whatever the why. There is no typed reason any more; the student sees the why ("Daniel's reason: Sick"). Group classes keep "Weather" or "Other" with a typed reason for now.
- More than 24 hours before: no penalty (Stated policy).
- Less than 24 hours before: the student gets a full refund and the coach gets 1 penalty point (Stated policy).
- At 5 penalty points the coach's profile is hidden from search, and it shows again as soon as the coach has fewer than 5, whether because points reset or because HiCoach staff removed one (Decided, Joshua, 9 Dec 2026; replaces "removed from search for 1 month"). Existing students can still book them (Stated policy). HiCoach staff can add and remove points from the admin panel.
- Points reset 14 days after the coach's last point (Decided; the current app uses 30 days).

Coach no-show (Decided): if the coach does not show up and the student cancels for that reason, the card hold is cancelled, the card is not charged, and any reserved credits go back to the student. The coach gets no penalty point. The coach must confirm the no-show (Decided). If the coach does not confirm, the student can contest it within the 48-hour contest window, and HiCoach decides using the chat and the dispute log (Decided). Changed by Joshua on 10 Dec 2026: the student reports it from 10 minutes into the lesson until it ends; a coach who says no leaves the student the contest window, but a coach who hasn't answered by the end of that day loses it, and the student isn't charged (see "Weather reports, coach no-show and contests").

Every cancellation deletes the lesson from the coach's and the student's Google Calendar (Decided).

### Coach journeys: rules decided 6 Dec 2026

Answers to the slice 2 plan's questions (`docs/superpowers/plans/2026-12-06-slice-2-coach-journeys.md`):

- Requests waiting inside a new coach holiday are declined automatically when the holiday is set (no penalty point; the student is told). The holiday review screen names them. For a series request, only its lessons inside the holiday are skipped.
- A one-off booking and a series request that want the same time compete like any two requests: accepting either declines the other whole, and both request cards say so beforehand.
- A coach who cancels within 24 hours for weather or because the student asked gets no penalty point.
- A reschedule request the coach has to answer (Decided, Joshua, 9 Dec 2026; the details are Recommended). Its "Reschedule requested" chip is amber, on Home, Schedule, Requests and the lesson, so it reads as something to act on; a request the coach sent keeps the quiet dashed Emerald chip, because it waits for the student. On the lesson, the box with the new time shows the booked time struck through above the time asked for, so it is clear which time replaces which, and the box is amber too when the coach must answer. The "Booked time" row under it stays as it is: the lesson is still booked for that time until the request is accepted.
- Wording (Decided, Joshua, 9 Dec 2026): the choice for the rest of a series reads "This and all future lessons", not "later"; a weekly class says "This and all future classes" to match (Recommended).
- A coach can cancel "This and all future lessons" of a series. It ends the series: every lesson from that one on is cancelled with the chosen reason, with a penalty point for each one less than 24 hours away (reason Other).
- A weather cancellation gives back the lesson's length in credit (a 90-minute lesson gives 1 h 30 min of credit), not always 1 credit.
- A coach can waive a late cancellation, or the charge for any cancellation where the student is still charged, until 2 weeks after the lesson's end time.
- A waiver can be partial (Decided, 6 Dec 2026; steps and changes refined the same day): the coach chooses how much to give back, in steps of 5 minutes of the lesson (1/12 of a credit). What is given back goes to the student as credit with that coach. The total the student gets back for a lesson (credit the rules already give back, plus every waiver) can never be more than the lesson's length. So a late cancellation, or "the student asked" inside the window, can be waived up to the whole lesson; a weather cancellation already gives the whole lesson back and has nothing left to waive; "the student asked" before the window is not charged since 7 Dec 2026, so it has nothing to waive either; weather stopping a lesson can be waived up to the time played. The coach can waive again, or change the amount given back, until 2 weeks after the lesson's end.
- Weather, not rain (Decided, 6 Dec 2026): the app says "weather", never "rain", because haze and the like stop lessons too. A cancellation for it is a "weather cancellation"; during a lesson the coach or student reports weather ("Report weather", "Weather stopped play at 9:20 am"). The lesson card's forecast and rain check are the exception: they may say "rain" (Decided, 8 Dec 2026).
- Amounts of credit are shown in hours and minutes (Decided, 6 Dec 2026): "1 h of credit", "1 h 30 min of credit", "35 min of credit", never as decimal credits ("1.5 credits", "0.58 credit") or "credit hours". One credit is 1 hour.
- Skipping a future series week (Decided, 6 Dec 2026): from a series, the coach can skip any future week, including weeks more than 4 weeks ahead whose lesson isn't created yet. It is a skipped week like any other: the student is told and can pick another time for that week. This is how a coach frees a held time for a lesson link. The coach can tick several weeks and skip them together (Decided, Joshua, 9 Dec 2026). (Recommended:) they are skipped all together or not at all: if one can no longer be skipped, none is, and the coach is told why. The student is told of each week, and can pick another time for each. The coach sees one line naming them all: "Ravi Nair's Mon 18 Jan, Mon 25 Jan and Mon 1 Feb lessons are skipped. Ravi Nair is told and can pick another time for each of those weeks."
- During a "From this lesson until…" period the series holds its new time, and its usual time is free for others; after the period it holds the usual time again (Decided, 6 Dec 2026).
- A week that becomes taken after a series change is sent, but before the student accepts it, is skipped when the change is accepted, like the weeks listed at sending; the notification names it (Decided, 6 Dec 2026).
- Suggesting another time (Decided, 6 Dec 2026): when someone can't have the time they wanted (a skipped week, a declined request, a time taken by another booking), HiCoach suggests alternatives: the nearest free times on the same day, and the same time on other days. The coach's or student's picker shows these first.
- An active series holds its weekly time in every future week, not only the 4 weeks whose lessons are created (Decided, 6 Dec 2026). The booking page never offers that time to anyone else. A coach who tries to send a lesson link for that time is shown whose series it is, and must move or cancel that week's series lesson first. The one exception is a one-off lesson confirmed before the series existed: that week of the series is skipped, and the student can pick another time for that week.
- A skipped week (Decided, 6 Dec 2026): a series week that can't happen at its time is skipped. It is not charged and uses no credit. The student is told and can pick another time for that week. Holidays, the exception above and the clashes below use it.
- Changing a series for a period (Decided, 6 Dec 2026): the series change sheet offers "This lesson only", "From this lesson until…" (with an end date; after it the series goes back to its usual day and time) and "This and all future lessons". A week that is taken at the new time does not stop the change: before sending, the picker lists those weeks ("Wed 23 Dec is taken"); each is a skipped week unless another time is picked for it.

### Weather

- Cancelled for weather: the card is still charged and the coach is paid; the student gets the lesson's length back as credit to book with that coach again (Stated policy, re-confirmed as Decided; "the lesson's length" replaces "1 credit", Decided 6 Dec 2026).
- Either the coach or the student can report weather that stops a lesson (rain, haze and the like). A coach's report takes effect automatically; a student's report needs the coach's approval. If the coach does not reply, the student's report is accepted (Decided).
- Weather stops the lesson: the card is charged in full, and the student gets credit for the time not played (Decided).
- Time played is rounded up to the next step each coach sets: 15, 20 or 30 minutes, or an hour. The default is 15 minutes (Decided). This replaces the earlier half-hour rule. Or the coach chooses "Whole lesson": the whole lesson counts as played however early weather stops it, so no credit comes back (Decided, 7 Dec 2026).
- Example with the default: a 1pm to 3pm lesson stopped by weather at 1:20pm counts 30 minutes played; the student is credited 1 h 30 min.
- Weather stops are counted month by month in coach insights (Decided).
- The coach's lesson card shows the chance of rain, and whether rain fell at the lesson's place in the hour before it starts, with a button to ask the student about the conditions (Decided, 8 Dec 2026; see Coach Home, lesson cards and earnings data, 8 Dec 2026).
- Weather reports by the coach, with the credit for time not played worked out automatically, are built with the coach journeys (slice 2, 6 Dec 2026); student reports and the coach's approval come with the student side.

### Reports and contests

- Reports that change the charge, such as a coach no-show or weather, must be made before the lesson's end time, when the charge runs (Decided).
- A student's weather report that the coach does not answer is accepted (Decided), 1 hour after the lesson's end (Decided by Joshua, 10 Dec 2026).
- The coach gets the same alarm-style pop-up for a student's weather report as for a booking (Decided).
- Students can report weather only from 1.5 hours before the lesson until it ends (Decided).
- Contest window (Decided): for 48 hours after the lesson's end time, either side can contest a report or cancellation reason they disagree with, such as a coach's weather report or a coach cancelling "at the student's request". HiCoach then mediates on the evidence.
- A coach's earnings for a lesson are paid out only after its contest window closes (Decided).

### Promo codes

- Coaches can create their own discount codes (Decided, 5 Dec 2026).
- The coach bears the discount: it comes out of the coach's share, not HiCoach's (Decided, 5 Dec 2026).
- A code can take the price to S$0 (100% off). Then nothing goes through Airwallex and no fee is taken (see Fees and payments).
- The fee (3.4% + $1) is worked out on the price after the discount (Decided, 5 Dec 2026).
- A coach's code can discount lessons, packages or both; the coach chooses which when making it (Decided, 5 Dec 2026).
- HiCoach still makes codes of its own and bears those discounts (Decided, 5 Dec 2026). A HiCoach code can be limited to specific coaches, sports, lesson dates or lesson times.
- Only one code can be used per lesson for now; this may change after feedback (Decided, 5 Dec 2026).
- When HiCoach bears a code, the coach still receives the full price minus HiCoach's fee worked out on the full price; HiCoach pays the discount (Decided, 6 Dec 2026). Example: a S$10 lesson with a HiCoach 50% code: the student pays S$5, and the coach receives S$10 − 3.4% − S$1 = S$8.66.

### Coach-issued credit refunds (Decided)

1. The coach chooses a lesson and issues a refund, including after the lesson has ended.
2. The refund is allowed up to 2 weeks after the lesson.
3. The refund is always in credits, even if the lesson was paid by card.
4. The coach's payout for that lesson is not reduced.
5. HiCoach's fee is not returned.

Partial refunds are allowed; how much is up to each coach's policy (Decided). The credits go to the student's balance with that coach (Decided). The 2-week limit is the one Joshua set on 1 Nov 2026: how long after a lesson a coach can still refund it. The 2 weeks run from the lesson's end time (Decided). Current app: coaches cannot refund; students ask support to refund unused credits.

### Payment links (Decided)

Purpose: make HiCoach the operating system coaches run their business on.

1. The coach creates a lesson or a package from their account.
2. The coach can send the link to the student, for example by WhatsApp.
3. The student opens the link in a web app. No mobile app is needed. The link opens straight onto the booking confirmation page with that coach, showing the lesson or package and its price, one click away from paying and confirming the booking (Decided, 2 Dec 2026). That single click works once the student is signed in and has a way to pay: a student who isn't signed in signs in with Google or Apple first (there is no guest checkout), a student with no saved card adds one or uses Apple Pay or Google Pay, and the bank may still ask for 3-D Secure.
4. The student signs in with Google or Apple; there is no guest checkout.
5. To confirm a lesson, the student checks the details and pays with Apple Pay, Google Pay or a card. The card is checked at booking, held 6 days before the lesson and charged at its end time, like any other booking (Decided).
6. A confirmed lesson is added to the coach's Google Calendar.
7. Once answered, the same link opens the booking details page.
8. When links close (Decided, 5 Dec 2026): a lesson link closes at the lesson's end time if the student hasn't accepted it. A package link shows the package's current price, so a price change by the coach shows on links already sent; it closes when the coach deletes or pauses that package, or cancels the link. A closed link says so and suggests asking the coach for a new one.

Link addresses (Decided, 5 Dec 2026: secure but easy to read, following common practice):

- A coach's booking page is public on purpose, so its address is readable: `hicoach.app/` plus the coach's name, for example `hicoach.app/daniel-reyes`. The coach can change it; if a name is taken, a number is added (`daniel-reyes-2`).
- A lesson or package link is private, so its address carries a random code and nothing personal: `hicoach.app/l/` for a lesson and `hicoach.app/p/` for a package, then 10 characters shown as two groups of five, for example `hicoach.app/l/K7QM4-XP2RD`.
  - The code comes from a cryptographically secure random generator and uses Crockford's base-32 letters and digits, which leave out I, L, O and U so nothing can be misread. That is about a million billion possible codes, so a link can't be guessed.
  - No names, dates or places appear in the address, so a forwarded or screenshotted link gives nothing away.
  - The server answers only over HTTPS, slows down anyone who tries many wrong codes, keeps link pages out of search engines and doesn't pass the address on to other sites.
  - Once a student claims a link, only their account can confirm or pay through it (see New students). If the coach cancels the lesson or package, the link shows that it was cancelled.

Sign-in (Decided): new students sign up with Google or Apple only, on both the web app and the mobile app. Existing students and coaches who already have an email-and-password login can keep logging in with it, so the login screen offers three options and the sign-up screen two. There is no guest checkout.

Sign in with Apple works on Android as well as iOS (Decided, 6 Dec 2026). On Android it uses Apple's web sign-in, which needs a callback route on the backend and a callback screen in the Android app.

- Students sign in with Google or Apple before paying. There is no guest checkout, so no guest profiles, one-time codes or account merging to build.
- Credits sit on the student's account. Signing in the same way in the mobile app shows the same account and credits.
- Both sign-in methods cost nothing per use. Sign in with Apple comes with the Apple developer account HiCoach already has for the App Store.
- Trade-off: a student with neither a Google nor an Apple account cannot pay through a link.

A link can set up a recurring series (Decided). For a lesson, the coach fills in the date, the time, whether it repeats, the lesson location (entered by the coach or left for the student), and who books the court (Decided). The coach also fills in which student it is for, a class title and notes, and for a series the start date and how often it repeats. The price comes from the coach's rate plus any travel fee, and the student sees it before accepting (Decided). The coach can set their own hourly rate for one link in place of their usual rate (Decided, 8 Dec 2026); see "Coach set-up, 7 Dec 2026". Airwallex confirmed that Apple Pay and Google Pay support holds, and that the amount charged can be lower than the hold (reply of 30 Nov 2026).

New students (Decided, 2 Dec 2026): when choosing which student a link is for, the coach searches their existing students by name, or picks "New student" if the student has no account yet. The coach does not type a name. The lesson shows "New student" until someone opens the link, signs up with Google or Apple and enters their name; from then on the class shows the name from that account. Once claimed, the link belongs to that account and no one else can claim it. For a child, the coach marks the link as being for a child; the parent opens it, signs up, adds the child's name and pays.

Lesson links and Invite: answers of 7 Dec 2026 (Joshua; slice 3):

- The Invite list. The names and mobile numbers a coach types to send their booking page are kept on HiCoach's server, so "Sent" shows on any device the coach uses. Each one is deleted when that student joins, or 90 days after it was added if they never do (Decided).
- "Add from contacts" shows only where the browser can read the phone's contacts (Chrome on Android). Everywhere else the coach types the name and number (Decided).
- Until the booking page where students pick a time is built (slice 7), the coach's booking page address shows a simple page: the coach's name and photo, and "Ask Daniel for a lesson link". It exists on the test site only (Decided).
- While a lesson link waits, other students can still book its time (as designed). If someone else books it first, the link says the time has been taken and shows the coach's booking page, so the student can pick a new time; the link then closes, and the coach is told (Decided; until slice 7 the booking page is the simple page above).
- A coach may send a lesson link for a time outside their weekly hours; the form says "Outside your weekly hours". A clash with the coach's Google Calendar warns but doesn't stop the link. A confirmed lesson, or a week a series holds, stops it, as already decided (Decided).
- Start times on New lesson and for a group class: every hour and half hour of the day, 12:00 am to 11:30 pm, so a lesson can start late at night and run past midnight (Decided, Joshua, 9 Dec 2026; the app had offered 5:00 am to 10:30 pm only).
- Until payments are built (slice 4), a student on the test site confirms a lesson link without paying, and the page says payment comes in a later update. Slice 4 adds the card step before launch (Decided).
- The "Package" choice on New lesson stayed hidden until packages were built (slice 5) (Decided). It is shown since 9 Dec 2026: see "Buying a package".
- When a coach changes their booking page address, the old address keeps forwarding to the new one and is never given to another coach (Decided).
- Until launch, lesson links use the test backend's own address; they move to `hicoach.app/l/` at cutover (a technical choice, Claude, 7 Dec 2026).

### Booking from chat (Decided)

Either the coach or the student can start a booking in chat (Decided). The coach can send an interactive booking card showing their schedule, which the student books from. Or the student can open the coach's interactive booking screen straight from the chat. What is built first, and everything else about chat, is under "Chat, 8 Dec 2026".

### Google Calendar sync (Decided)

- Coaches: a confirmed lesson creates an event, a cancellation deletes it, and a reschedule moves it. The coach's busy times block their availability.
- Students: the same read and write. When choosing a slot, the student sees which slots don't clash with their own schedule.
- Apple Calendar is supported as well as Google Calendar (Decided).
- Screens mention a calendar only when one is connected (Decided, 5 Dec 2026): a line such as "The lesson leaves your Google Calendar and Priya's" names only the calendars that are connected, and disappears when neither person has connected one.
- Connecting a calendar is optional for students, and onboarding prompts them to connect one in a step or two (Decided).
- Build note: Google requires a public app that uses Calendar scopes to complete a verification process ([Google Calendar API scopes](https://developers.google.com/workspace/calendar/api/auth)). Start it early.
- The coach's Google Calendar (Decided, Joshua, 9 Dec 2026, unless marked Recommended):
  - Built first, for coaches. The student's calendar ("which slots are free for me" on the booking page, and lessons in their calendar) came after, as its own piece (see "The student's Google Calendar").
  - What HiCoach reads: the list of the coach's calendars, and when they are busy, never what an event is called or says. Schedule shows such a time as "Busy". (Recommended: showing the event's name would need the coach to let HiCoach "see and download any calendar", a bigger ask, and HiCoach would then hold private event names.)
  - Which calendars block a slot: the coach's main calendar by default; the coach can tick others.
  - Where lessons are written: a calendar named "HiCoach" that HiCoach makes in the coach's Google Calendar, not their main one. HiCoach only asks Google for calendars it made. (Recommended:) HiCoach switches it to shown when it makes it; Apple's Calendar app on an iPhone that reads the Google account needs it switched on once, so HiCoach shows "Using Apple's Calendar app? Turn on HiCoach here", linking to Google's page for it.
  - What goes in: confirmed lessons, and group classes from the moment the coach creates one. The coach's own holidays stay out. A lesson that moves moves its event; a cancelled lesson or class loses its event.
  - Event title: "[HiCoach] Tennis Lesson with Bradley" (the lesson's sport, and the student's first name; for a child's lesson, the child's). A lesson or class with its own title uses it in place of "Tennis Lesson": "[HiCoach] Backhand clinic with Bradley". A group class names its students: "[HiCoach] Tennis Group Class with Bradley, Mei and Aisha" (Recommended: up to three first names, then "and 2 more"; every name is in the description), kept up to date as students join and leave; with no students yet, "[HiCoach] Tennis Group Class".
  - The lesson's place is the event's location. The description says: "Booked with HiCoach. To move or cancel this lesson, open it in HiCoach: (link). Deleting it here doesn't cancel the lesson." No price and no notes.
  - An event deleted or changed in Google Calendar: the lesson doesn't change. HiCoach notices, puts the event back as the lesson says, and tells the coach in the app: "Lessons can only be cancelled in HiCoach. We've put Tennis Lesson with Bradley back in your calendar." No app can stop a person deleting events in their own calendar.
  - "Add to calendar" (Decided, Joshua, 9 Dec 2026): a coach whose lessons don't go into Google Calendar by themselves gets an "Add to calendar" row on a confirmed lesson's screen. A coach who has connected Google Calendar doesn't, because HiCoach puts a deleted event back within 15 minutes. Details (Recommended): the row saves a calendar file that Apple's Calendar, Outlook and Google Calendar all open (on an iPhone, Safari offers to add it), with the same title, place and description as the HiCoach calendar's event. It shows until the lesson ends, also when Google has stopped HiCoach's access. It is a copy: a lesson moved or cancelled later doesn't change it, so the coach adds it again. (Recommended, 11 Dec 2026:) An open group class has it too, as a link under the place, until the class ends. The file names the students in it at that moment, so a student who joins later isn't in the copy. A week of a weekly class says "Add just this class to calendar" and adds that one week, not the whole series, because a week can be skipped or cancelled on its own.
  - (Recommended:) One Google account per coach to start. Busy times are read again every 15 minutes and once more when a student books or a coach sends a link. (As built, 10 Dec 2026:) "Once more" is just before a student's booking is saved, and when the coach checks a time on the lesson link or group class form, at most once a minute. A time the coach made busy in Google Calendar a minute ago is then refused ("That time isn't free any more. Pick another time.") or warned about on the form. If Google doesn't answer, the busy times already held are used and the booking goes ahead. Disconnecting removes the coach's upcoming lessons from their Google Calendar, deletes the busy times HiCoach held and gives up its access.
  - (Recommended, 9 Dec 2026, as built:) Which events: confirmed lessons and open group classes that haven't ended and start within the next 12 weeks, the same weeks busy times are read for; later ones go in as the weeks pass. A lesson or class that is over keeps its event. A group class's description also lists every student's full name ("Students: Chloe, Alex Tan, Priya Lim"). An event the coach moves in Google Calendar is put back too, and the coach is told "Lessons can only be moved in HiCoach. We've put Tennis Lesson with Bradley back as it was." (for a class, "Classes can only…"). If the coach deletes the whole HiCoach calendar, HiCoach makes it again with every event, without telling them. Connecting the same Google account again uses the HiCoach calendar already there. The location is the place's name, followed by its Google Maps address when it has one. The coach's Google Calendar screen says "Your lessons and group classes go into a calendar called HiCoach in your Google Calendar. Move or cancel them here in HiCoach: a lesson deleted or moved there is put back.", and, for iPhone users, "Using Apple's Calendar app on an iPhone? Switch the HiCoach calendar on once, on Google's page." with a button to Google's page (calendar.google.com/calendar/syncselect). The "put back" notice is recorded in the app's notices now and shown when the notifications slice adds the coach's notices list.
  - Connecting from the phone app (Recommended, 10 Dec 2026): Google's page opens in the phone's own browser. Afterwards a small HiCoach page opens the app again at its Google Calendar screen, with an "Open HiCoach" button in case the phone doesn't do it by itself. The app opens only that screen from such an address, never another. To be tried on a real Android phone and iPhone once the phone builds start.
  - Cost: Google charges nothing for the Calendar API; from 1 Apr 2027 it charges only above 1,000,000 requests a day (about 100 to 200 a day per coach).
- The student's Google Calendar (Decided, Joshua, 10 Dec 2026, unless marked Recommended):
  - Where lessons go: a calendar called "HiCoach" in the student's (or parent's) Google account, as for coaches. It holds the confirmed lessons and open group classes they pay for. Titles name the coach: "[HiCoach] Tennis Lesson with Daniel"; a child's: "[HiCoach] Chloe's Tennis Lesson with Daniel". (Recommended:) A lesson with its own title uses it, without the name when the title already has it ("[HiCoach] Chloe's backhand with Daniel"); a class with two children names both ("[HiCoach] Chloe and Ethan's Tennis Group Class with Daniel"). The description links to the lesson's page on hicoach.app and says deleting it doesn't cancel the lesson.
  - On the booking page, times that clash with the student's own calendar are marked "Busy for you", and can still be booked. A line explains it: "Busy for you: your Google Calendar has something then. You can still book it."
  - An event the student deletes stays deleted: HiCoach doesn't put it back or tell anyone. Their calendar is theirs, and the lesson is still on. (Recommended:) It stays deleted even if the lesson later moves; an event the student changed is left as they made it until the lesson itself changes. A cancelled lesson leaves their calendar.
  - Where they connect: a "Google Calendar" page (hicoach.app/account/calendar, linked from their home), and a "Add your lessons to Google Calendar" card after their first booking. (Recommended:) The card shows only after their very first booking from a booking page, while nothing is connected. Disconnecting takes their coming lessons out of Google Calendar. Busy times are read from their main calendar only, every 15 minutes, as for coaches; there is no choice of calendars for students yet.
  - The privacy policy (hicoach.app/privacy) has a Google Calendar section: what is read and written, no selling, advertising or AI training, deletion on disconnecting, and Google's "Limited Use" sentence. For the lawyer to check.
- Build note: Apple has no simple web API for iCloud Calendar; the server-side route, CalDAV, needs each user to create an app-specific password. The practical route is the iPhone app reading and writing the phone's own calendars, with the user's permission. Changes made while the app is closed then reach the Apple calendar the next time the app runs.

### Coach insights (Decided)

Shows each coach, month by month (Decided):

- Earnings, cancellations and weather stops.
- Hours taught.
- How full their schedule is, as a percentage of their available hours that were booked.
- Students who haven't booked in 30 days (Decided): a list showing each student's last lesson date, with a button that opens the chat with that student, so the coach can message them, send a payment link or offer a package. This replaces a rebooking-rate figure, which gave the coach nothing to act on.
- Students with unused credits, each showing their credit balance.

Also shown (Decided): upcoming earnings from confirmed lessons, student no-shows, how fast the coach answers booking requests, and profile views (total and unique), which was decided in Feb 2026.

Earnings dashboard (Decided, 8 Dec 2026): monthly averages, earnings lost to weather and other reasons, and the coach's top students by cancellation rate, revenue, time taken to finish packages and distance travelled. See Coach Home, lesson cards and earnings data, 8 Dec 2026.

Holiday outlook (Decided, 5 Dec 2026): a calendar that shows the coach when their students will be away, so they can plan, for example by taking their own holiday in a quiet week.

- Each day and week is shaded by how many of the coach's students are on holiday and how much income that takes away: the darker the shade, the more students and money away.
- Tapping a day or week shows who is away and the income lost, for example "6 students away · S$1,840 less than usual".
- Income lost is the lessons that the students' holidays cancel, each valued at that lesson's price. Over a holiday period it includes the lessons the student's recurring series would have produced in it.
- It covers the holidays students set for themselves and the ones the coach set for a student.
- The figures come from the backend; the app never works them out. It sits with the coach's insights and schedule, designed in area 3 (coach business).

### Payouts and earnings

- Coaches are paid on time and can track their earnings in the app (Stated policy).
- Payouts go through Airwallex, from HiCoach's own Airwallex account (Decided, 7 Dec 2026).
- Where the money sits (Decided, 7 Dec 2026; replaces the 4 Dec decision that Airwallex holds the money and HiCoach only shows the balances, because Airwallex no longer offers connected accounts): every payment goes into HiCoach's own Airwallex business account. The coach wallet is HiCoach's record of what it owes each coach; the money behind it is in HiCoach's accounts until the coach is paid out.
- Condition (Decided, 7 Dec 2026; changed 8 Dec 2026, see Payments: HiCoach as the coaches' business tool: the slice is built and tried with test cards, and the lawyer confirms before any real payment is taken): a Singapore fintech lawyer confirms this setup before the payments slice is built, not only before launch. Holding money owed to coaches and paying it out later can count as a payment service under the Payment Services Act, which needs an MAS licence. The lawyer is asked which of these HiCoach should be, and what the terms must say:
  - The coaches' agent: each coach authorises HiCoach to sell their lessons and take payment for them. The Act excludes a commercial agent acting for the payer or the payee, but HiCoach also serves students, and MAS has published nothing on a platform in that position ([MAS Payment Services Act FAQ](https://www.mas.gov.sg/-/media/mas-media-library/regulation/faqs/pd/faqs-on-payment-services-act-2019/payment-services-act-faq--19-april-2024.pdf)).
  - The seller: HiCoach sells the lessons itself and coaches are its contractors, so the money is HiCoach's own income and not a payment service. Then HiCoach's turnover for GST is the full lesson price, not only its fee: past S$1 million a year HiCoach must register and charge 9% GST on lessons, and HiCoach answers to students for every lesson. HiCoach's accountant checks the GST side.
  - Students' money for "Paid per lesson" packages, held up to the package's expiry before the coach earns it, is the part to ask about most.
- Paying coaches (Decided, 7 Dec 2026): the Sunday payouts stay. HiCoach's backend works out each coach's withdrawal; Joshua (an admin) approves the list in the admin panel; the payouts are then sent from HiCoach's Airwallex account. To confirm with Airwallex in writing (Open): that the payouts can be sent through Airwallex's payout API, or as one batch, rather than one by one by hand (Joshua chose automatic sending on 9 Dec 2026, so this answer is needed before the first real payout), and that HiCoach's own merchant account may take payments for lessons given by independent coaches.
- Coaches' bank accounts (Decided, Joshua, 9 Dec 2026; was Recommended): a coach adds their bank account in the app before their first withdrawal. It is saved with Airwallex only, as a payout recipient, and HiCoach keeps only Airwallex's recipient ID and the last 4 digits of the account number. HiCoach's own database never holds a full account number, and staff don't see one in the admin panel.
  - What a coach gives (Decided, Joshua, 9 Dec 2026): a Singapore bank account only: the bank, picked from a list, the account number, and the name on the account. No PayNow number and no overseas account. HiCoach keeps which bank it is beside Airwallex's recipient ID and the last 4 digits, to show "DBS / POSB account ending 4321". The name on the account goes to Airwallex and is not kept.
  - The banks on the list (Recommended, 9 Dec 2026): DBS / POSB, OCBC, UOB, Standard Chartered, HSBC, Citibank, Maybank, CIMB, Bank of China, RHB, GXS Bank, Trust Bank and MariBank. Each is on the Association of Banks in Singapore's list of banks that take instant transfers (FAST), and the bank codes come from its list of 29 Apr 2026. The account number is checked for the number of digits that bank uses (a POSB account has 9, a DBS account 10), so a mistyped number is caught before it reaches Airwallex.
  - Changing it (Recommended, 9 Dec 2026): a coach has one bank account at a time and can replace it. The one it replaces is removed from Airwallex. A payout goes to the account the coach has when the payout is sent.
  - No bank account, no withdrawal (Recommended, 9 Dec 2026): the wallet says to add a bank account, and withdrawing is refused until there is one. Where HiCoach has no Airwallex keys (a test site with payments off), the wallet works as it did before: no bank account is asked for and the tab says no money is sent.
  - In the coach app (Decided, Joshua, 9 Dec 2026): the bank account screen opens from the Wallet tab, which shows "Paid to your DBS / POSB account ending 4321." with a Change button (or "Add your bank account to withdraw." with Add), and from a "Bank account" row in Settings under Profile. Tapping Withdraw without a bank account opens the screen instead of withdrawing. Replacing a bank account asks once first: "Replace your DBS / POSB account ending 4321? Your next payouts go to the new account.", with Replace and Not now; a first bank account is saved without asking. The name on the account starts as the coach's own name, which they can change. Recommended details, 9 Dec 2026: the bank is picked from a drop-down list that starts empty ("Choose your bank"); once picked, the screen says how many digits that bank's account numbers have ("OCBC account numbers have 10 or 12 digits."); spaces and dashes can be typed in the account number; the screen ends with where the number is kept ("saved with Airwallex ... HiCoach keeps only the last 4 digits"). Where payments are off, the screen says "Bank accounts can't be added here yet." and shows no form.
- Sending the payouts (Decided, Joshua, 9 Dec 2026): automatic from the start. Joshua approves the Sunday list in the admin panel and the panel tells Airwallex to send every transfer; there is no stage where transfers are typed in by hand. So the sending can be built and tried in Airwallex's test environment, but real payouts wait for Airwallex's written answer (open decision 13).
- A payout that fails (Decided, Joshua, 9 Dec 2026), such as a wrong account number or a closed account: the money does not go back into the coach's wallet. The payout is held, the coach is told and can replace their bank account, and staff send it again from the admin panel; one still held on the next Sunday goes with that Sunday's list.
- Holding a payout back (Decided, Joshua, 9 Dec 2026): before approving the Sunday list, staff can hold one coach's payout back with a typed reason, and release it later. The rest of the list is sent.
- A buffer stays in the Airwallex account for refunds and chargebacks (Decided, Joshua, 9 Dec 2026; was Recommended): the panel shows Airwallex's balance beside the list's total. The list can't be approved when the balance doesn't cover it, and the panel warns when paying it would leave less than S$500. The S$500 can be changed later.
- The Payouts page in the admin panel (Recommended details, 9 Dec 2026; built on the server the same day):
  - What it lists: "To send now", the withdrawals whose Sunday has come; "With Airwallex", the transfers on their way; "For a later Sunday"; and "Lately", the last 30 that were paid or failed, with Airwallex's reason for a failure. The Payouts link in the bar counts what is waiting to be sent.
  - Approving: the button names the total and the number of payouts ("Approve and send S$1,409.72 in 1 payout"). If the list is no longer the one on the screen (a coach's payout was reduced by a chargeback, or someone else approved it), nothing is sent and the page asks to check and approve again. Each transfer is then sent in the background, with "HiCoach payout" as the words on the coach's bank statement.
  - Who may approve (Decided, Joshua, 9 Dec 2026): only named people. The Staff page marks who "Approves payouts". Only they can press "Approve and send" and "Send again now", the two buttons that move money, and the page records who approved each payout. Everyone else on the staff list can still see the Payouts page and hold a payout back or release it.
  - Naming them (Decided, Joshua, 9 Dec 2026): only someone who already approves payouts can give that to another staff member, or take it away, on the Staff page. The first one is named once with a command when the panel is set up, the way the first staff member is added. Nobody can take it from themselves, so there is always at least one. Recommended details: someone who approves payouts can be removed from the staff list only by another who does, so the rest can't remove them; a person removed from the staff list and added again doesn't approve payouts until named again.
  - Never paid twice: every transfer carries its own request number, and Airwallex refuses a second transfer with the same number. If Airwallex's answer is lost on the way, HiCoach first asks Airwallex whether it has a transfer with that number before trying again. A transfer that couldn't be handed to Airwallex is tried again every 5 minutes.
  - What came of each transfer: Airwallex tells HiCoach with a message, HiCoach also asks every 5 minutes, and staff can ask at once with "Check with Airwallex now". A withdrawal counts as paid on the day Airwallex says its transfer was paid. A coach's bank can still turn a paid transfer away, so HiCoach keeps asking for 3 days after; one turned away becomes a failed payout.
  - What the coach sees on a withdrawal: "To be paid on Sun 13 Dec", "On its way to your bank", "Paid on Sun 13 Dec", "Couldn't be paid: check your bank account, and HiCoach will send it again", or "On hold while HiCoach checks it". The reason staff typed for a hold is for staff only. The coach gets a notification when a payout is paid and when one fails.
  - A held payout stays held, Sunday after Sunday, until staff release it. One that is already with Airwallex can't be held.
  - A coach with no bank account (possible only for a withdrawal made before bank accounts were asked for): the row says "No bank account" and isn't sent until the coach adds one.
  - A chargeback while a transfer is with Airwallex can't be taken off that transfer, so the wallet goes below zero as the chargeback rules say. If the transfer then fails, the amount owed comes off the withdrawal before it is sent again.
  - If the Airwallex account is set to have a second person approve transfers inside Airwallex, the page says "Waiting for approval in Airwallex" until that is done.
- What Airwallex's documentation says (read 9 Dec 2026; not Airwallex's written answer, so open decision 13 stays open): its service for businesses that take payments for others ("Payments for Platforms") always registers each seller with Airwallex, either as a full account or as a lighter "ledger account" that is paid only to a bank account in the seller's own name. Its plain payout service, which pays any saved recipient from HiCoach's own balance, is what is built here, as decided on 7 Dec. Everything that talks to Airwallex sits in one part of the backend (`Payments::Airwallex`), so if Airwallex asks for ledger accounts, that part changes and the wallet, the bank account screen and the Sunday list stay as they are.
- Earning interest on the money (Stated by Joshua, 7 Dec 2026: he wants to; Open until the lawyer answers): money above the buffer may be moved to an interest-bearing business bank account, such as GXS or MariBank (both about 0.88% a year in 2026), with HiCoach keeping the interest. This needs the lawyer to agree and the terms to say plainly that HiCoach keeps the interest. The money stays in a bank deposit that HiCoach can withdraw at any time, so every Sunday's payouts and every refund can always be paid. Singapore's deposit insurance covers S$100,000 per depositor per bank.
- The wallet is for coaches only (Decided, 4 Dec 2026). A coach's earnings collect in their wallet; when the coach withdraws from the app, the money is paid out to their bank on the next Sunday. A withdrawal made by Saturday 23:59 Singapore time is paid out that Sunday. There is no minimum withdrawal and no withdrawal fee: 3.4% + $1 on each payment is HiCoach's only fee. Students have no wallet.
- Home's money figure (Decided, 6 Dec 2026; replaces the "This week" figure decided on 5 Dec): Home shows the coach's earnings for the current month, after HiCoach's fee, which is what the coach actually receives. Charges the coach keeps count, including a late cancellation, waived or not. The figure comes from the backend; the app never adds it up. Details (Decided, 6 Dec 2026):
  - Home shows two month figures. "Earned so far": everything that reached the coach's wallet this calendar month (Singapore), by the date it was earned: lesson and cancellation charges after the fee, plus package money as it is earned (an upfront package when bought, a per-lesson package as each credit is used). "More booked": confirmed lessons later this month that are not charged yet, at their expected payout: reserved credits at their per-credit value, and the rest as a card payment minus the fee. Built with package progress, 9 Dec 2026.
  - There is no weekly figure on Home.
  - More earnings detail, like a dashboard (Decided, 8 Dec 2026): see Coach Home, lesson cards and earnings data, 8 Dec 2026. Home's money card opens it, and Home also shows a few figures about the coach's students (Decided, 8 Dec 2026).
  - Home keeps the best-month milestone ("December so far … of your best month"): it compares "earned so far" with the best earlier calendar month's earnings, both after the fee.
  - Wording on Home (Decided, 6 Dec 2026, Joshua asked for "month-to-date earnings and expected" money): the "earned so far" figure is labelled "Month to date"; "more booked" is a line under it, "S$762.80 expected from booked lessons", hidden at S$0; the milestone reads "December to date" and "S$1,601.88 of your best month, S$4,689.84". The app does not say "payout" here, because a payout is the Sunday transfer to the coach's bank.
  - Fee rounding (Decided, 6 Dec 2026; replaces "rounded down" so HiCoach's revenue is never below what the rate predicts): HiCoach's fee on each payment is rounded up to the cent. Example: a 90-minute lesson at S$65 an hour costs S$97.50; 3.4% of that is S$3.315, so the fee is S$3.32 + S$1 = S$4.32 and the coach receives S$93.18. At the S$1.04 minimum charge the fee is S$1.04 (S$0.04 rounded up + S$1), so the coach receives S$0.

Package money (Decided):

- Each coach chooses, per package, "Paid upfront" or "Paid per lesson".
- Paid upfront: the package money, minus the fee, goes into the coach's wallet when the student buys the package. This suits coaches who discount packages in return for cash upfront.
- Paid per lesson: the fee (3.4% + $1) is taken once, on the package payment. The rest is held in HiCoach's account and goes into the coach's wallet as each credit is used. Each credit is worth the package price minus the fee, divided by the number of credits (Decided, 4 Dec 2026). Example: a 10-credit package for $1,000 has a fee of $35, leaving $965, so each credit used puts $96.50 in the coach's wallet and a 2-hour lesson puts in $193. Using credits carries no new fee. Rounding (Decided, 7 Dec 2026): each credit's value is rounded down to the cent and the leftover cents go on the last credit (see Decisions from the plan review).
- Only coaches who are verified, or who have completed their first package, can choose "Paid upfront" (Decided, 4 Dec 2026; was 5 packages). A package counts as completed once all its credits have been used.
- If a coach with upfront packages leaves or is removed, they repay students' unused credits under the terms: HiCoach takes the value from the coach's wallet balance and refunds the students. This is the one exception to the no-refund rule for credits.
- A coach cannot delete their account while any student still holds package credits with them.

Chargebacks:

- When a student disputes a card charge with their bank, the coach pays (Decided).
- The amount is recovered from the coach's next payouts. If those aren't enough, the coach's balance goes negative and payouts pause until it is cleared. Coaches agree to this in the terms (Decided).
- "HICOACH" shows clearly on card statements, so students recognise the charge instead of disputing it (Decided).
- Evidence is kept for every lesson: booking, acceptance, calendar events, chat and reports. HiCoach submits it to fight the dispute (Decided).
- Each lesson is paid out only after its 48-hour contest window closes (Decided).
- 3-D Secure (Decided):
  - Run it when a student first saves a card, and whenever the bank asks for it on a later payment (Airwallex cannot guarantee it runs only once). We do not request it ourselves on later payments, so checkout stays frictionless. Package purchases run it whenever the bank asks: the student is present, and it moves fraud-chargeback risk on packages away from the coach. If the bank asks for it on a lesson hold, the student gets a push notification and an email with a link to confirm the payment; if they have not confirmed it by 24 hours before the lesson starts, or by the moment their free cancellation ends if that is earlier, it is treated as a failed hold and the lesson is cancelled (Decided by Joshua, 9 Dec 2026: the same deadline as every other hold, see "No lesson without its money held"; this replaces the earlier cutoff, the end of the calendar day before the lesson). If the bank asks for it at booking (on the card check, or on a hold placed at booking), the student must approve it on the spot, however far ahead the lesson is; if they don't, the booking is not made (Decided). The deadline applies only when the bank asks later, at the hold placed 6 days before the lesson. If a student's first card is entered while buying a package, that is when the card is saved, so the check runs then. Airwallex could not confirm an account setting that turns it off for all later payments (reply of 30 Nov 2026).
  - It is often frictionless: the bank checks in the background, and the student only sees a challenge, such as a code or a banking-app approval, when the bank judges the payment risky. Airwallex lets HiCoach set risk-score ranges for when it runs, or force it on a payment ([Airwallex 3D Secure docs](<https://www.airwallex.com/docs/payments/integration-options/web-checkout/native-api/3d-secure-authentication/native-api-(for-api-versions-on-or-after-2024-06-14)>)).
  - Lesson charges at the end time happen without the student present, so 3-D Secure cannot run on them. The liability shift does not carry over to these later charges: fraud chargebacks on them stay with HiCoach and the coach ([Ravelin](https://www.ravelin.com/blog/card-payment-liability-shift-for-chargebacks)).
  - The liability shift covers fraud disputes only. Disputes such as "lesson not received" rely on the evidence and the contest window.

### Disputes (Stated policy)

There is no GPS or in-app check-in. HiCoach mediates disputes and decides on the evidence.

### Decisions from the plan review, 7 Dec 2026

Joshua's answers to the questions in `docs/reviews/2026-12-07-plan-review.md`. Where a rule here differs from an earlier one, this one applies.

Money:

- Airwallex's price for a card payment (Stated by Joshua, 10 Dec 2026: "airwallex actually takes 3.3% + 0.5 now"; this replaces the 2.9% + S$0.50 he gave on 7 Dec 2026): 3.3% + S$0.50 on each payment with a Singapore-issued card. Cards issued outside Singapore aren't taken (Decided by Joshua, 9 Dec 2026; see "Singapore cards only"), so their price no longer matters. Not known yet (Open): the price for PayNow, and any fee for a hold that is released, the zero-amount card check, a payout or a chargeback.
- What HiCoach keeps at that price is its fee minus Airwallex's: 0.1% + S$0.50 of each Singapore card payment, before chargebacks, HiCoach-paid promo codes and running costs. Nearly all of it is the fixed S$0.50; the percentage passes through to Airwallex.

  | Payment (Singapore card) | HiCoach's fee | Airwallex takes | HiCoach keeps |
  | --- | --- | --- | --- |
  | S$80 lesson | S$3.72 | S$3.14 | S$0.58 |
  | S$100 lesson | S$4.40 | S$3.80 | S$0.60 |
  | S$1,000 package | S$35.00 | S$33.50 | S$1.50 |
  | Lesson paid with credits | S$0 | S$0 | S$0 (the fee was taken on the package) |

- What a package earns HiCoach (Open, 10 Dec 2026; Joshua raised it: HiCoach earns more when students pay per lesson). A package is one payment, so HiCoach's S$1 and Airwallex's S$0.50 are each taken once, however many lessons the package holds. Ten S$100 lessons paid one by one leave HiCoach S$6.00; the same lessons as one S$1,000 package paid by card leave S$1.50. Recommended: the S$1 is charged for each hour of credit in a package instead of once, so a coach pays the same for a lesson however the student pays (a 10-hour package for S$1,000: 3.4% + S$10 = S$44.00, and HiCoach keeps S$10.50 on a card). Until Joshua decides, the fee on a package stays 3.4% + S$1, taken once (see Package money).

- The wallet shows two amounts, available and pending, and a withdrawal takes only what is available (Decided, 7 Dec 2026). Money earned from a lesson, a lesson charge or a cancellation charge, is pending until that lesson's 48-hour contest window closes, then available; the pending amount shows the date it becomes available, for example "S$160 available from Mon 14 Dec". Upfront package money has no contest window, so it is available as soon as it reaches the wallet (Decided, 7 Dec 2026).
- A cancellation charge that fails (Decided, 7 Dec 2026). When a student is charged for cancelling and there is no hold yet, the charge can fail. Then it is tried again until the end of that day, Singapore time. If it still fails at the end of the day, the charge is dropped: the lesson stays cancelled and the student is not stopped from booking again. Since early cancellation became free the same day (see Rules below), this can only happen to a late cancellation with no hold yet, when a coach's cancellation window is longer than 6 days.
- A failed hold cancels the lesson immediately, with no grace period (Decided; confirmed again 7 Dec 2026). The two exceptions already decided stay: a 3-D Secure request at the 6-day hold, and cards that don't transfer at cutover.
- Expired credits on a "Paid per lesson" package (Decided, 7 Dec 2026): when the credits expire unused, the money still held for them goes into the coach's wallet.
- Rounding a credit's value on a "Paid per lesson" package (Decided, 7 Dec 2026; closes the Open point in Payouts and earnings): each credit's value is rounded down to the cent, and the leftover cents go on the last credit, so the coach always receives the whole package money after the fee. Example: a 10-credit package for S$955 has a fee of S$33.47, leaving S$921.53; nine credits put S$92.15 each in the coach's wallet and the last puts in S$92.18. When credits are used in parts, the use that finishes the package pays out whatever is left.
- PayNow at package checkout (Decided, 7 Dec 2026): PayNow is shown first, with card and Apple Pay or Google Pay on the same screen under it.
- Legal review (Decided, 7 Dec 2026): for now the lawyer's review covers the wallet setup (since 7 Dec, HiCoach holding the money: see Payouts and earnings). Package credit terms, the early-cancellation charge and coach-exit refunds are not added to it.

A coach who leaves:

- A coach can't delete their account or leave HiCoach while they still have obligations (Decided, 7 Dec 2026). Unused package credits held by their students already count (Payouts and earnings). What else counts is Open; Recommended: upcoming confirmed lessons, and a wallet balance below zero.
- When a coach with "Paid per lesson" packages does leave or is removed, each student gets back the money still held for their unused credits: each credit's value, the part that was going to the coach (Decided, 7 Dec 2026). HiCoach's fee on the package is not returned.
- Still Open: who covers students when HiCoach removes a coach whose wallet holds less than the value of unused credits on "Paid upfront" packages.
- The admin panel shows coaches who have not been answering messages or lesson requests, so HiCoach can act (Decided, 7 Dec 2026). How long without an answer puts a coach on the list is Open.
- Lesson timings in the admin panel (Decided, Joshua, 9 Dec 2026), so HiCoach can see what is going on and whether notifications need improving:
  - Every lesson and group class keeps its history, each step with its time and who did it: asked for or sent as a link, accepted (by the coach, or the student confirming a link), declined, expired with nobody answering, taken by another booking, taken back by the student, moved, cancelled (by whom, and why), back on after a holiday was removed, and for a group class each student joining or leaving.
  - "Seen": the first time the other side opens a cancelled lesson or class (the student its page, the coach its details screen) is recorded. Example: Daniel cancels Priya's Sunday lesson at 11:00; Priya opens it at 11:40; it was seen 40 minutes later.
  - The admin panel's Lessons page finds a coach's or student's lessons and classes by name or email and shows each one's history, with how long each answer took.
  - Its Response times page shows, over the last 30 days, for all coaches and for each coach: how long coaches take to answer a booking, students to confirm a lesson link, either side to answer a request to move a lesson, and the other side to see a cancellation. Each shows how many, the typical time (the middle one), the slowest 1 in 10 (Recommended), and how many nobody answered.
  - Counting: the hours from 10 pm to 10 am Singapore time aren't counted, as for the coach's reply time in chat, but an answer given during those hours counts the night time up to it (Joshua). A request at 11 pm answered at 10:30 am took 30 minutes; one at 11 pm answered at 11:20 pm took 20 minutes.
  - The history starts when this is built: lessons made earlier show only when they were made and cancelled.
  - Recommended: phone alerts and emails don't get their own "sent" and "opened" times yet; the in-app message's read time and the "seen" step cover it for now.

Rules:

- Penalty points have no cap for one event, for now (Decided, 7 Dec 2026): a coach who cancels five lessons at short notice in one go gets five points. The rest is unchanged and confirmed the same day: at 5 points the coach is out of search (changed 9 Dec 2026: only until they have fewer than 5, not for 1 month), and points reset 14 days after the last one.
- Removing a coach holiday that has not started yet (Decided, 7 Dec 2026): the series weeks it skipped come back, but only lessons that start more than 24 hours after the holiday is removed, so no student is put back inside a cancellation window without warning. One-off lessons the holiday cancelled stay cancelled: the coach is shown which ("1 lesson stays cancelled: Marcus, Sat 19 Dec") with a button to send that student a lesson link. Students are told which lessons are back on.
  - Penalty points the holiday gave stay when it is removed (Decided, 7 Dec 2026): the lessons less than 24 hours away stay cancelled, so the students were still affected.
  - Requests the holiday declined stay declined when it is removed, and the coach's proposals it lapsed stay lapsed (Decided, 7 Dec 2026). The students were told and can ask again.
  - Where (Decided, 7 Dec 2026): the coach taps the holiday on Schedule, then "Remove holiday". A review screen first shows which lessons come back and which stay cancelled, as when setting one. Each holiday is removed on its own: a coach with two holidays can remove one and keep the other.
  - A holiday that has started can be removed too (Decided, 7 Dec 2026; replaces "that has not started yet" above). The days already past stay recorded as holiday (Recommended): the holiday ends the day before it is removed, so today is free to book again, and one that started today is removed whole. Lessons come back under the same 24-hour rule.
  - Your holidays (Decided, Joshua, 9 Dec 2026: the page must show clearly which holidays the coach set, and a coach can set more than one; the details are Recommended). Tapping a holiday on Schedule, "Your holidays" beside "Set a holiday" on Schedule, and "Your holidays" under "Me" on "Who is away?" open one page listing every holiday the coach set that hasn't ended, soonest first. Each is a card: a calendar tile with its first day (filled emerald while it is on), its dates, its length and the day the coach is back ("4 days · You're back Mon 28 Dec."), and when it starts ("Starts in 12 days", or "On now"), with "Change dates" and "Remove" under it. The holiday tapped on Schedule is outlined. "Add another holiday" sets a new one; with none set the page says so and offers "Add a holiday". The days of every listed holiday can't be picked for another. After a holiday is set, changed or removed, the done screen also offers "See your holidays".
  - The done screen after changing or removing a holiday (Recommended, 9 Dec 2026): the old dates struck through and the new ones beside them, then each lesson by name and time under "Back on", "Stays cancelled" and "Cancelled by the new dates", then who was told.
  - Changing a holiday's dates (Decided, 7 Dec 2026): the coach can edit the dates, and the system treats it as removing the holiday and setting a new one with the new dates, so each follows its own rules. Recommended: the coach sees one review screen with the result of both, and each student is told once, about what actually changed for them; a lesson in both the old and the new dates stays cancelled and its student is not told again. The new dates give a penalty point only for a lesson they newly cancel less than 24 hours away.
  - The "send a lesson link" button (Decided, 7 Dec 2026): the line naming the lessons that stay cancelled is shown now; the button is added when lesson links are built in the app.
- Proposing more than one time (Decided, 7 Dec 2026): a student who asks to reschedule can offer more than one possible time, and the coach accepts one of them or declines, so the two agree sooner. How many times (Decided, 7 Dec 2026): no limit by default; a coach can set a limit in their settings (the choices, and turning reschedule requests off, are in Coach set-up, 7 Dec 2026, below). A coach who proposes a reschedule can offer several times too, under the same limit (Decided, 7 Dec 2026).
  - Several times are for moving one lesson only (Decided, Joshua, 7 Dec 2026): a change to a series ("this and later weeks", or until a date) offers one new time, because each time would need its own week-by-week clashes sorted out.
  - A time that is taken before it is picked (Decided, Joshua, 7 Dec 2026): a waiting request doesn't hold its times, so one of them can be booked by someone else, fall in a holiday, or get too close to pick before the other side answers. That time shows "No longer free" and can't be picked; the others still can. The request is declined, as a single-time request is today, only when none of its times is free any more, and it lapses only when the last of its times can no longer be picked (or the lesson starts).
- Early cancellation is free (Decided and confirmed, 7 Dec 2026; replaces "a student who cancels, even in advance, is still charged". Distance surcharges, Charging and credits, Lesson packages, Cancellations and Coach journeys were edited to match the same day). A student who cancels before the coach's cancellation window closes is not charged: any hold is released, nothing is taken from the card, and credits reserved for the lesson go back to the student with their original expiry. No new credit is given, because nothing was paid. The coach receives nothing for that lesson and HiCoach takes no fee. The same applies when the coach cancels before the window because the student asked, so there is nothing to waive in either case. A cancellation inside the window is unchanged: the student is charged in full at that moment, the coach receives their rate minus the fee, and the coach can waive it. Why: most booking apps cancel free before a cutoff, and a charge for cancelling early would put new students off.
  - Confirmed by Joshua, 7 Dec 2026: "no card charge" includes a distance surcharge, so the coach's choice to still charge the surcharge when no trip happens now applies to weather cancellations and late cancellations only.
  - Wording (Recommended). On the booking page: "Free to cancel until 24 hours before the lesson. After that you pay S$80. Rescheduling is always free, if Daniel accepts the new time." On the cancel screen, early: "Cancel Sat 19 Dec, 10:00 am? Nothing is charged." Late: "It's less than 24 hours before the lesson, so you pay S$80 and get no credit."
- Admin panel sign-in (Decided, 7 Dec 2026): HiCoach staff sign in with Google, limited to HiCoach's own Google accounts with 2-step verification turned on. Every chat a staff member opens is logged: who opened it, which chat, and when.
  - Details (Decided, Joshua, 8 Dec 2026): HiCoach's Google accounts are its Google Workspace accounts at @hicoach.app; a personal Gmail address can't sign in. 2-step verification is required for everyone in HiCoach's Google Workspace admin console, and the panel relies on Google's sign-in for it rather than checking each person itself. Only staff on the panel's staff list get in: Joshua is the first, and a staff member adds or removes others by email. A @hicoach.app account that isn't on the list is refused, and removing someone shuts them out at their next click.
  - The admin panel's first piece (Decided, Joshua, 8 Dec 2026): staff sign-in and the staff list, then the chats: reading any chat (each opening logged), the "not answering" list, reported chats, and a staff message labelled "HiCoach". The payout approval, coaches, sports, promo codes, banners and settings come in later pieces.
  - The admin panel's coaches piece (Decided, Joshua, 9 Dec 2026): the verified badge is given by HiCoach staff on their own judgement (an ID, a coaching certificate, a call), with a short note of what they checked; who gave it and when is recorded, and staff can take it away with a reason. Staff can add a penalty point to a coach and remove one; the point stays on record with who did it, when and why. A reported chat can be marked as dealt with, recording who and when; the Reported list shows the open ones. Staff sign-ins are not cut off after a set time (Joshua did not choose the 12-hour sign-out). Merging two sports waits while a coach teaches both (they have a rate for each): staff see that coach's two listings side by side and keep one; the other is removed, its lessons, weekly lessons, classes and price changes move to the kept sport, and lessons already booked keep their price.
  - The admin panel's students piece (Decided, Joshua, 9 Dec 2026). A Students page lists every login that isn't a coach or on the staff list, newest first, searchable by name, email or WhatsApp number, with three views: All, With unused credit, and Owes money. Each row shows the name, email, number, children, their coaches, the credit left (for example "3 h of tennis with Daniel Reyes, expires Thu 1 Oct") and anything owed. One student's page shows:
    - Their details: email, WhatsApp number, how they sign in (Google, Apple or a password), when they joined, and when they were last seen (the last time they used the app or the student pages, recorded at most once an hour, from when this is built).
    - This year so far (from 1 Jan, Singapore time): how many lessons they cancelled themselves out of the lessons booked for a day this year, for example "3 of 20 lessons (15%)", and what they spent, card charges for lessons and packages less money their bank took back in a dispute.
    - Their children and the children's other parents, the coaches they have been with, their credit by coach and sport with its expiry, their saved cards (brand, last 4 digits, expiry), anything owed (linked to the Unpaid page), their upcoming lessons and their past lessons, and links to their chats (opening a chat is logged as before). Opening a student's page isn't logged, like a coach's page.
    - Staff actions, built after the page: extend a credit's expiry date, with a typed reason that is kept (no money moves; the coach is paid when the hours are booked, as now); stop a student booking, with a typed reason (they can't book, confirm a lesson link, buy a package or join a class until staff lift it, and those pages say "Your account can't book right now. Message HiCoach on WhatsApp."; lessons already booked stay and are charged as usual; coaches aren't told); and change one upcoming lesson's date and time, length or place, with a typed reason (it changes at once, since staff act after both sides agreed; the coach and the student are both told; the price follows the coach's rate for the new length, and the card hold is redone as usual).
    - Stopping a student booking, the details (Decided, Joshua, 9 Dec 2026). A stop is on one login: another parent of the same child can still book and pay for them. A weekly lesson booked before the stop carries on, its new weeks made and charged as usual, and asking for another time for a week the coach skipped counts as part of it. The student can still move, answer a request to move, or cancel a lesson already booked. Nobody is sent a notification when a stop is set or lifted: staff explain in WhatsApp, and the student sees "Your account can't book right now. Message HiCoach on WhatsApp." where they would book. Lifting needs no reason; who set and lifted each stop, when, and the reason are kept.
    - Changing an upcoming lesson, the details (Decided, Joshua, 9 Dec 2026). Only a confirmed lesson that hasn't started can be changed. Staff change its day and time, its length (30 min to 3 h, in steps of 30 min) and its place, picked on a map as in the coach app so the distance charge is worked out again, with a typed reason that is kept with who did it and when. A new time or length that clashes with the coach's other lessons, weekly lessons, group classes or holidays is refused: the same check as accepting a reschedule. For a lesson of a weekly lesson, staff choose "This lesson" or "This and later lessons". "This and later" moves every week from this one to the new day and time, as an accepted "this and all later" reschedule does (a week the new time can't have is skipped and the student told); it gives every week from this one the new length, refused if a week already made would then clash; and it gives them the new place. The price is the lesson's rate for its new length, and the card hold is redone as usual. The coach and whoever pays are told (lesson_changed_by_hicoach); the reason stays with staff.
- What v2 has at launch (Decided, 7 Dec 2026): Apple Calendar sync, the holiday outlook calendar, coach promo codes, the booking card in chat, coaches adding a new sport, the showcase video and students seeing their own Google Calendar on the booking page are all essential and are built before v2 replaces v1. `docs/roadmap.md` lists every feature and when it is built.

Slice 2's open questions (Decided, 7 Dec 2026; numbers as in the slice 2 handover, section 6.1):

- Question 2, a lesson whose price is S$0 that is cancelled for weather, or stopped by weather: a free lesson stays free. No credit comes back and there is nothing to waive.
- Question 3, a series request that clashes with another series for only a few weeks, because that series was moved onto its time for a period: the coach can accept the request. The clashing weeks are skipped weeks, and the student is told the specific dates on which their lesson is not held. This applies when the other series' move is confirmed; a move still waiting for an answer holds no time. It replaces refusing the whole request.
- Question 4, a reschedule request nobody answers in time: the lesson stays as booked, and the side that asked is told so.
- Question 5, a coach cancels a lesson link the student has not accepted: nothing follows from it, because the lesson was never confirmed. There is no reason to pick, no charge and no penalty point. The link shows that it was cancelled.
- Question 6, "package" or "credits" on the cancel sheet: "credits", for one lesson and for all later lessons alike ("1 h of credit goes back to Lisa's credits").
- Question 7, weather and "This and all future lessons": weather cancels one lesson, never a series. "This and all future lessons" offers only "The student asked" and "Other".
- When a coach can cancel for weather: only for a lesson that starts within the next 2 hours, or is under way (Decided: confirmed by Joshua, 7 Dec 2026).
- A coach who picks "Other" must type the reason. The student sees it, and so does HiCoach in the admin panel.
- Question 8, one message for "all later": a student whose series is ended gets one notification listing the cancelled dates, not one for each lesson.
- Holiday length: there is no maximum. A holiday longer than one month shows a warning with its length before the coach confirms, in case the dates were a slip, for example "This holiday is 3 months long. Is that right?" (wording Recommended).
- A lesson that overlaps a holiday at all is inside it and is cancelled, including one that runs past midnight into the holiday's first day (11:30 pm to 12:30 am).
- Lines that say who was told name the person who gets the message. For a child's lesson that is the parent: "Lisa is told", not "Chloe is told".
- First names are used in these lines; when two people in one line share a first name, full names are used ("Sarah Koh and Sarah Chen aren't charged").

Hosting (Decided, 7 Dec 2026):

- Production keeps one Cloud Run instance always on, so the app never waits for the server to start. Staging switches off when idle. Google Cloud setup says the same.
- The chat connection is open only while the chat screen is showing; everywhere else new messages arrive by push. This is the cheapest way to run chat.
- Cloud Run has a maximum number of instances, so a rush of traffic can't use up the database's connections. A connection pooler is added when traffic needs it. The real database's `max_connections` is checked when it is set up.

The app:

- No signal (Decided, 7 Dec 2026): the app keeps the last loaded Home and Schedule on the phone. With no connection it shows them read-only, marked "Last updated 8:45 am"; every action still needs a connection. The copy lives on the phone only, so it adds no running cost.
- Notifications (Decided, 7 Dec 2026): before the notification work is planned, check what iPhone and Android allow (breaking through Focus and silent mode, how often an app may notify). Users get a small notification settings screen. Decided (Joshua, 9 Dec 2026): it lets a coach turn the daily briefing off; nobody can turn off notices about things waiting on their answer. The check, done 9 Dec 2026: on iPhone an alarm that sounds through silent mode and Focus needs either Apple's approval for "critical alerts" (kept for things like health and security) or, from iOS 26, the phone's alarm feature (AlarmKit), which the coach allows once and which rings at a time the app set beforehand; an ordinary "time-sensitive" notice gets through Focus only if the coach allows it. On Android 14 and later a full-screen alarm is on by default only for calling and alarm apps; any other app must ask the coach to switch it on in the phone's settings. Still to find out on a real iPhone: whether a booking request that arrives out of the blue can ring as an alarm, since the phone's alarm feature rings at a time set beforehand.

### Coach set-up, 7 Dec 2026

Joshua's answers to the slice 6 questions (plan `docs/superpowers/plans/2026-12-07-slice-6-coach-setup.md`).

- Where the settings live (Decided): tapping the coach's photo or initials at the top of Home opens "Your profile and settings"; on a computer it is also at the bottom of the left menu.
- The "Rate and packages" step (Decided): until packages are built (slice 5) it sets the hourly rate only and says "Packages come soon". Since 9 Dec 2026 it also opens the coach's packages, and no longer says "Packages come soon" (see "The packages a coach offers").
- Cancellation window choices (Decided, with shorter windows and a night-before choice added by Joshua): 2, 4, 6, 12, 24, 48 or 72 hours before the lesson, or the night before at a time the coach picks (Decided: on the hour from 6 pm to 10 pm). The night-before window closes at that time on the day before the lesson, Singapore time: "Free to cancel until 8 pm the night before." Confirmed by Joshua, 7 Dec 2026, with how it is offered: the coach first chooses "hours before the lesson" or "a time the night before", then the hours or the time. The default stays 24 hours. A change applies to lessons booked after it; lessons and series already booked keep the window they were booked with (rule 11 of the plan review).
- Minimum booking notice choices (Decided): none, 1, 2, 3, 6, 12 or 24 hours. The default is none.
- The same hours on several days (Decided, Joshua, 8 Dec 2026: a coach who coaches the same hours every day sets them once and applies them to all days or to specific days). How (Recommended, built in the app): the sheet that opens for a day has "Same hours on" under its times, with the six other days to tick and "Every day" to tick them all. Its button then names what it does ("Set for Mon and 2 more days", "Set for every day"), and the ticked days get exactly the open day's hours in place of their own. A day off is copied the same way ("Also a day off on"). Nothing is saved until the coach saves the week, so the result shows in the week's list first.
- Price rises on recurring lessons (Decided): a rise reaches a series' lessons that start 14 days or more after the student is told, or from a later date the coach picks (added by Joshua; Decided: the date can't be sooner than 14 days after the student is told). The student can cancel the series free, as always. A price drop reaches lessons not yet held straight away.
- New prices, Joshua's answers of 8 Dec 2026 (Decided):
  - Any new rate, a rise or a drop, is for new bookings at once. The coach chooses whether it also reaches all their recurring classes, specific ones, or none. For each recurring class it reaches, it is a rise or a drop against that class's own rate: a rise starts 14 days or more after the student is told (in the app: from the first whole day that is 14 days or more away), or on a later date the coach picks; a drop reaches the class's lessons not yet held straight away. Students whose class changes are told.
  - Lessons booked one-off keep the price they were booked at, for a rise and for a drop. With a rise, those students are told the new rate is for new bookings and their booked lessons keep their price.
  - Lesson links already sent keep the price they were sent with.
  - One start date for the whole change, not one per recurring class.
  - The coach can call off a planned rise before it starts; its students are told it is off. A new change for a class replaces the rise planned for it, and the 14 days count again from the new message.
- Custom prices on lesson links (Decided, confirmed by Joshua on 8 Dec 2026): New lesson has an hourly rate box that starts with the coach's rate for the sport; the coach can change it for that link only. The same limits as a sport's rate apply (S$1.04 to S$1,000 an hour). The lesson, or a series and its lessons, keep that rate, and price changes to the coach's rate don't reach a link already sent.
- Photo and showcase video (Decided): a photo (JPG, PNG or HEIC, cropped square in the app) and one video up to 60 seconds and 100 MB (MP4 or MOV), kept in a private Google Cloud Storage bucket and shown through signed links. They show to students at once, with no review first; HiCoach can remove either from the admin panel.
  - Upload details (Recommended, 8 Dec 2026, to confirm with Joshua): a photo can be up to 10 MB. The set-up step "Photo and video" counts as done once both are added; until then it says which one is still missing. The app checks the video is 60 seconds or shorter before sending it, since the server can't measure a video's length. A new photo or video replaces the old one, which is deleted.
- Changing what a coach teaches (Decided, Joshua, 9 Dec 2026: the coach can remove a sport, and change its rate by tapping it; the details are Recommended). On "What do you teach?" each sport opens its rate when tapped: the price sheet (the same one as Settings, Rates) for a sport with a rate, which asks whether the new rate reaches recurring classes, or the Rate step for a sport without one. Each sport has a remove button, the only sport too. It asks first ("Stop teaching Tennis?"), says the sport's packages are deleted, and for the only sport says to add the one the coach teaches next; the step can't be saved with no sport. The server still refuses to remove a sport with lessons to come or with student credit left, with its own message.
- Adding a new sport (Decided): the coach picks from HiCoach's list, or types a name that isn't there; it joins the list and search at once. From the admin panel HiCoach can rename or merge sports, and move a coach's listing from one sport to another (added by Joshua), for example a coach listed under "Paddle" moved to "Padel".
- Distance surcharges (Decided): slice 6 saves the coach's tiers (up to 5, whole km, whole dollars), where their trips start (an address or postal code) and whether the surcharge is charged when no trip happens. Picking lesson places from Google Maps and adding the surcharge to prices come in their own piece, now that Joshua has made a Google Maps Platform key (8 Dec 2026; see "Lesson places from Google Maps, 8 Dec 2026").
- Reschedule requests (Decided, with "no reschedules" added by Joshua): the coach's limit is on how many times one reschedule request for one lesson can offer. The choices are no reschedules, 1, 2, 3 or 5 times, or no limit (the default). Decided (confirmed by Joshua, 7 Dec 2026): with "no reschedules" a student can't ask to move that coach's lessons (they can still cancel, under the window), and the coach can still propose one new time.
- Weather step (already Decided, 5 Dec 2026, rule 11 of the plan review): a lesson keeps the step it was booked with, like its rate and window. The choices are 15, 20, 30 or 60 minutes (see Weather). Joshua added on 7 Dec 2026 a fifth choice, "Whole lesson" (Decided): when weather stops a lesson, however early, even 1 minute in, the whole lesson counts as played and no credit comes back. A weather cancellation before the lesson starts is unchanged (the lesson's length comes back as credit), and the coach can still waive.
- Becoming a coach (Decided: confirmed by Joshua, 7 Dec 2026): a new Google or Apple login that signs in to the coach app is made a coach with a coach profile at once; the set-up path's first step, "Account", is that sign-in. Coaches are not reviewed before they can be booked; the verified badge is separate.

### Requests on Home, 8 Dec 2026

- The coach's Home shows the lesson requests waiting at a glance, easy to see and to answer (Decided, Joshua, 8 Dec 2026).
- They take little room until the coach opens them, and the number waiting always shows (Decided, Joshua, 8 Dec 2026).
- How (Recommended, built in the app): when requests wait, Home's day starts with one row, closed: the number waiting, "Requests waiting", and who asked ("James Wu, Sarah Koh and 2 more"). Tapping the row opens it: the two oldest as the same cards as on Requests, with Accept and Decline, so the coach answers without leaving Home, and "See all 4 requests", which opens Schedule on Requests. Tapping the row again closes it. It starts closed each time the app opens. With none waiting, Home shows nothing for them. On a computer the row sits above the day's lessons.

### New lesson button, 8 Dec 2026

- The coach always has a button to create a lesson and share its link, by WhatsApp or as a link to copy (Decided, Joshua, 8 Dec 2026).
- How (Recommended, built in the app): on a phone, "New lesson" floats above the tabs on Home and Schedule; on a computer it is the main button at the bottom of the left menu, on every screen, with "Invite students" under it (Joshua, 10 Dec 2026; the small Invite button on a phone's Home keeps the short word). It opens New lesson, and sending the link opens "Share the link": WhatsApp, Messages, Mail, the phone's other apps, or Copy. The "Send a lesson link" lines on a free day or week stay.
- The button creates both one-to-one lessons and group classes (Decided, Joshua, 8 Dec 2026): New lesson starts with the choice "Lesson" or "Group class" (see Group classes).

### Group classes (Decided, 7 Dec 2026; details Open)

Group lessons are bookable, not only a tag on a coach's profile, and v2 has them at launch. What Joshua decided:

- A coach creates a group class with a capacity, a description and any prerequisite.
- Students join in two ways: the coach sends a link to each student, who confirms separately; or students find the class in the app and join while there is space.
- The coach can hide a group class from particular students.
- The coach decides what happens when a class is not full, for example whether a 2-person class that only 1 student joins is charged as a private lesson.
- Paying: packages don't fit group classes. A student either pays per class, or pays a monthly subscription and signs up for that month's classes.

Joshua's answers of 8 Dec 2026 (Decided unless marked):

- Creating one: New lesson's first choice is "Lesson" or "Group class". A group class has a sport, a date and time, a place, a capacity from 2 to 30 (and no more than the largest class size the coach has a rate for, see below), a description and any prerequisite. Sending it opens "Share the link", as for a lesson.
- One link for the whole class. The coach shares it, for example in a WhatsApp group; anyone with it can join while there is space, and each student confirms separately.
- Rates by class size. The coach sets an hourly rate for each student by how many are in the class, for example S$100 for one, S$60 each for two, S$50 each for three, S$55 each for four; the figures are the coach's own choice. Each rate has the same limits as any rate (S$1.04 to S$1,000 an hour).
  - Where they are set (Decided, Joshua, 8 Dec 2026): the coach keeps their usual rates by class size for each sport, and a new class starts with them; the coach can change them for that class only, as with a lesson link's rate. The one-student rate starts as the sport's hourly rate.
  - The largest size with a rate is the most a class takes (Decided, Joshua, 8 Dec 2026, replacing the earlier recommendation that a bigger class pays the last rate): with rates for 1, 2, 3 and 4 students, the coach's classes take up to 4. A coach who wants a class of 6 sets rates for 5 and 6 as well. A class needs a rate for every size it can run at, from "Needs at least N students" up to its capacity; when the coach doesn't choose a capacity, it is the largest size with a rate.
  - What a student pays (Decided, Joshua, 8 Dec 2026): the rate for the number of students confirmed when the class starts, times the class's length. The link page shows every rate and how many have joined so far, so a student sees what they would pay before they confirm.
- When the class isn't full, the coach picks one of these when creating it, and students see it on the link page before they confirm:
  - Run it with however many join.
  - Cancel it if fewer than a number the coach sets have joined 24 hours before it starts; nobody is charged.
  - If only one student joins, it runs as a private lesson at the coach's one-student rate.
  - With rates by class size these come down to one setting (Decided, Joshua, 8 Dec 2026, with the check moved from 24 hours before to the night before): "Needs at least N students", from 1 to the capacity. With 1 the class always runs, and a student alone pays the one-student rate. With more, the class is cancelled the night before if fewer have joined, and nobody is charged. The night before is 8 pm on the day before the class, Singapore time (Decided, Joshua, 8 Dec 2026).
  - A class is also cancelled, with nobody charged, when the coach cancels it, or when the student who started it cancels it (Decided, Joshua, 8 Dec 2026; see "A student starts a class" below).
- One-off classes and classes that repeat every week are both built. Monthly subscriptions come later.
  - Joining a weekly class the coach made (Decided, Joshua, 8 Dec 2026, replacing the earlier answer that the student chooses on the link page): the coach has already set the class as weekly, so the student only accepts or declines. A student who joins has a place in every week's class until they leave it, as with a recurring lesson. The choice between every week and one class is for a student who starts a class when booking a time (see "A student starts a class" below).
  - Weekly classes (Decided, Joshua, 8 Dec 2026):
    - A weekly class runs every week until the coach stops it. That is the default; the coach can set an end date when creating it.
    - It holds the coach's time every week from the moment it is made, even with nobody in it yet, until the coach cancels it or a week is cancelled automatically for not meeting its conditions. Nobody else can book that time. (A one-off class keeps the earlier rule: it holds its time only once a student has joined.)
    - Each week is checked on its own at 8 pm the night before. A week with fewer students than the class needs is cancelled for that week only, nobody is charged, and the students keep their places in later weeks. A week nobody is in by then is cancelled the same way, which frees the time for that week (Recommended, following from the rule above).
    - A week whose time is already taken when the class is made (a confirmed lesson, a recurring lesson's held week, a holiday or a one-off class) is skipped, as a recurring lesson skips it; the first week must be free (Recommended).
    - Nothing else weekly can share a weekly class's time (Decided, Joshua, 8 Dec 2026). A coach can't accept a weekly lesson request there, can't send a weekly lesson link or make a second weekly class there, and can't move a weekly lesson onto it. Each is refused, naming the class ("Your weekly class Beginners' clinic has this time every Wednesday. Another weekly lesson or class can't take it."), not skipped week by week. One lesson or one-off class at a week of the class is simply taken. Once a class has ended its time is free again.
      - When the class's first date is still ahead, the weeks before it can be used (Decided, Joshua, 8 Dec 2026, replacing the earlier answer that this is refused too). A weekly lesson, or a second weekly class, runs in those weeks and stops the week before the class's first one. The student gets a message, and the link page and the coach's screens show, the dates it runs between, how many lessons that is, and why it stops: "Your weekly lesson runs from Wed 16 Dec to Wed 3 Mar, 12 lessons. It stops there because Daniel's weekly class Beginners' clinic has this time from Wed 10 Mar." It does not start again after the class.
      - It needs at least two weeks before the class. With one, it is refused as above: one lesson isn't weekly, and the coach can send a single lesson instead (Recommended).
      - A class that has already started leaves no such gap: a week of it that was skipped or cancelled doesn't make room for something weekly (Recommended).
      - Moving a weekly lesson for good onto a time where a weekly class starts later stays refused; the coach can move it until a date before the class instead (Recommended).
      - A weekly lesson that has stopped holds no time after its last week, and is ended once its last lesson is over (Recommended).
    - How it is built: each week is a class of its own, made 4 weeks ahead by a daily job, as a recurring lesson's lessons are. All weeks share the one link, which shows the next class to come. When the class is made, a request waiting for the time of one of its first weeks is declined and a lesson link there closes, as when a lesson is confirmed (Recommended).
- A student starts a class (Decided, Joshua, 8 Dec 2026). When a student books a time with a coach, they can choose to make it a group class of up to the coach's largest class size, for example 4. They also choose whether they are joining every week or once: once means the class on the date they booked. The two choices are called "Every week" and "Just once" (Decided, Joshua, 8 Dec 2026). After booking they share the booking as a link with friends; a friend who joins through the link is confirmed in the class.
  - The sizes a student can choose are the sizes the coach has a rate for in that sport (Decided, Joshua, 8 Dec 2026), so the coach's usual rates by class size are kept in Settings. A coach with a rate for one student only offers one-to-one lessons.
  - The coach accepts the booking as they accept any booking request, seeing the class size asked for; friends who then join through the link are confirmed without the coach accepting each one (Decided, Joshua, 8 Dec 2026).
  - Each student pays the rate for the number who have joined, as in a class the coach creates; with nobody else joined, the student pays the one-student rate (Decided, Joshua, 8 Dec 2026).
  - Built with the booking page where students pick a time (slice 7).
- Parents: a parent joins for a child, as with lesson links. A parent with two children can take one place or two, one for each child who joins.
- The coach's time: a group class holds its time only once at least one student has confirmed. Until then other students can still book that time, as with a lesson link; if someone does, the class link says the time has been taken (Recommended, the lesson link rule).
- Until payments are built (slice 4), students on the test site join without paying, as with lesson links.

Built so far (8 Dec 2026), the server side of a one-off class for the coach (plan: `docs/superpowers/plans/2026-12-08-group-classes.md`; the link page, the app's form and weekly classes follow):

- A class starts on the hour or half hour and runs 30 minutes to 3 hours, as a lesson link does (Recommended). It can't be made for a time a confirmed lesson, a recurring class or a holiday takes; outside the coach's weekly hours or busy in Google Calendar only warns.
- The title is up to 60 characters, the place up to 120, the description up to 600 and the prerequisite up to 300.
- Until the usual-rates setting is built, a new class's form starts with the rates, size and minimum of the coach's last class in that sport, or with the sport's hourly rate for one student.
- The class's address is `hicoach.app/g/` and a code like a lesson link's. The ready-made message reads "Hi, I'm running a tennis group class: Wed 16 Dec, 8:00 am at Kallang Tennis Centre, for up to 4 students. See the details and join here: hicoach.app/g/K7QM4-XP2RD".

Built next (8 Dec 2026), the link page where students join (`hicoach.app/g/CODE`):

- The page shows the class, its description, how many places are taken, what each student pays for each class size, the fewest students it needs, and any prerequisite. A student signs in, then ticks "Me" and types the name of each child who is joining; each takes one place (Decided, Joshua, 8 Dec 2026: up to three children's names at a time, and the form shows again while there is space).
- The first student to join takes the coach's time. From then the class blocks that time as a confirmed lesson does: a lesson link, booking or reschedule there is refused, a recurring class skips that week, and requests waiting for the time are declined.
- If someone books the time before anyone has joined, the class closes: its page says the time has been taken and shows the coach's booking page, and the coach is told.
- Once a class is full its page says so. Once it has started nobody can join.
- A student leaving a class, the coach cancelling one, a coach's holiday over a class and the checks for too few students are under "Leaving and cancelling a class" below.

Leaving and cancelling a class (8 Dec 2026):

- Classes and lessons follow the same rules (Decided, Joshua, 8 Dec 2026: "classes and lessons follow the same rules"). A class keeps the cancellation window the coach had when it was made, as a lesson does (a weekly class keeps it for every week). A coach who cancels a class less than 24 hours before it gets a penalty point, as with a lesson. What follows says how each rule is applied to a class.

- A student leaves (Decided, Joshua, 8 Dec 2026). A student with a place has "Cancel my place" on the class page (one button for each learner the account pays for). For a weekly class a pop-up asks "Do you want to cancel just this class, or the entire series?", with "Just this class" and "The entire series". Just this class gives up that week's place and keeps the place in every other week. The entire series gives up the place in every week still to come, and later weeks are made without the student. For a one-off class the pop-up asks only "Cancel your place in this class?". The coach is told who left and how full the class now is.
  - A place can be cancelled any time before the class starts, and the student can join again while the class is open (Recommended).
  - Nothing is charged for leaving until payments for classes are built. By the rule above, a student who leaves after the coach's cancellation window has closed will then be charged as for a late lesson cancellation; the amounts are on the "Still open" list below and are decided with payments.
  - A one-off class that nobody is in any more stops holding the coach's time, as before its first student joined (Recommended).
  - On the link page the pop-up is about the next class of a weekly class. Giving up one later week only comes with the student's own list of classes in the student app (Recommended).
- The coach cancels a class (Recommended, 8 Dec 2026; Joshua has not answered this one yet). The class's screen in the app has "Cancel class". A week of a weekly class asks "Cancel which classes?", with "Just this class (Wed 16 Dec)" and "This and all future classes". The students in the classes cancelled are told once, nobody is charged, and the time is free again.
  - "This and all future classes" ends the weekly class the day before that week: no later week is made or held. Earlier weeks still to come go ahead.
  - A class can't be cancelled once it has started.
  - The coach gives a reason, as for a lesson (Recommended, from "the same rules"): "Why are you cancelling?" with Weather or Other. Weather cancels one class only, and only from 2 hours before it starts. Other needs a typed reason, which the students and HiCoach see. "The student asked" isn't offered: a class has several students, and each can cancel their own place.
  - Penalty point (Decided, Joshua, 8 Dec 2026). Cancelling for Other less than 24 hours before the class starts gives the coach 1 penalty point: one for the class, however many students are in it (Recommended). Weather gives none. The sheet says so before the coach confirms ("You get 1 penalty point, because the class is less than 24 hours away.").
  - A class nobody is in is taken back with no reason and no penalty point, like a lesson link nobody has accepted (Recommended). It asks only "Cancel this class?".
  - Until payments for classes are built, nobody is charged whatever the reason. Whether a weather cancellation then charges the students and gives the class back as credit, as it does for a lesson, is decided with payments.
- The coach's holiday (Decided, Joshua, 8 Dec 2026: "The holiday trumps the classes"). Setting a holiday cancels every group class in its dates that hasn't started, one-off or a week of a weekly class. The students are told and nobody is charged. The review lists the classes before the coach confirms ("Classes to cancel"), and the button counts them ("Set holiday and cancel 2 lessons and 1 class"). A weekly class carries on after the holiday.
  - Removing the holiday later, or changing its dates, doesn't bring a cancelled class back; the coach makes it again if they want it (Recommended).
  - A holiday set less than 24 hours before a class that has a student in it gives the coach 1 penalty point for that class, as for a lesson (Decided, Joshua, 8 Dec 2026). The review says so on that class and shows the short-notice warning. A class nobody is in gives none (Recommended).
- The checks for too few students (Decided, Joshua, 8 Dec 2026). A class with fewer students than it needs is cancelled: its students are told, the coach is told, and nobody is charged. A week of a weekly class is cancelled for that week only. There are two checks:
  - The 8 pm check. At 8 pm every evening, Singapore time, each class that starts the next day is checked.
  - One more check by the coach's cancellation policy (Decided, Joshua, 8 Dec 2026: "one more check to be done according to the coach's cancellation policy"). A class is checked again when its cancellation window closes, because until then a student can still leave for free and leave the class short. Example: with a 2-hour window, a class at 8:00 am is checked at 8 pm the night before and again at 6:00 am.
  - The second check only happens when the window closes later than 8 pm the night before: a window of a few hours, or "the night before" at 9 pm or 10 pm (Decided, Joshua, 8 Dec 2026: "Yes, as built"). With the default 24-hour window, or any window that has closed by 8 pm the night before, the 8 pm check is the only one: nobody can leave for free after it, so the class can't fall short without the student paying. The window is never checked before 8 pm the night before, so a class keeps until then to fill.
  - After its last check a class runs with whoever is in it (Recommended).
  - A class nobody is in at a check is cancelled too, even when it needs only 1 student (Recommended).
  - A class made after a check has passed isn't given that check (Recommended).
  - The class's screen and its link page say when a second check comes ("It is checked again 2 hours before it starts.").
- A cancelled class's page says why: the coach cancelled it (with the coach's typed reason, or "for the weather"), the coach is away then, or fewer students than it needed were in it at one of the checks. For a weekly class the page moves on to the next week's class.

Classes in Schedule and Home (Decided, Joshua, 8 Dec 2026):

- Schedule: a class shows at its time in the day list and the week view, with its name and how many have joined ("2 of 4 joined"). Tapping it opens the class. A class nobody has joined yet shows too, marked as waiting like a lesson link the student hasn't confirmed, because it doesn't hold the time yet. A class that started with nobody in it, that lost its time to another booking, or that was cancelled is not shown.
- Home: today's classes sit in today's list with the lessons, by start time. A class with at least one student can be what is next, today or on a later day.
- Money on Home ("booked this month"): a class counts what the students who have joined would pay at the current class size, after HiCoach's fee. An empty class counts nothing. A class with fewer students than it needs counts nothing either, since it is cancelled the night before unless more join (Decided, Joshua, 8 Dec 2026).

Still open, for later pieces: what a subscription includes (every class, or a number of classes) and what happens to classes not taken; how a subscription is charged each month, and HiCoach's fee on it; what is charged when one student cancels late or doesn't show up, and when weather stops the class, when there are no credits to give back; a waiting list; students finding classes in the app, and hiding a class from particular students.

### Coach Home, lesson cards and earnings data, 8 Dec 2026

Joshua's feedback on the coach's Home and lesson screens. What he asked for is marked Decided. The details Claude filled in are marked Recommended and wait for his yes. Nothing in it is still open (decisions 15 to 19 are answered). His answers of the same day are built in.

Notes from the last lesson:

- A lesson with no note of its own yet shows the note from the student's previous lesson, and says so: "Your previous note" for the coach's private note and "Previous note for Marcus" for the note the student sees. Once the coach changes a note on this lesson, it is labelled "Your private note" or "Note for Marcus" (Decided, 8 Dec 2026).
- Which lesson is "previous" (Recommended): the latest earlier lesson with the same student, coach and sport that has that note. Each of the two notes is looked up on its own, so a lesson can show its own private note and a previous note for the student.
- The label carries the date of the lesson the note came from (Recommended): "Your previous note · 5 Dec".
- Changing it (Recommended): "Edit details" opens with the previous note filled in. It becomes this lesson's note only when the coach changes its text; saving another field, such as the title, leaves it a previous note.
- The student's side (Recommended): the student sees the note for them the same way, marked as the note from their last lesson, until the coach writes a new one.

Weather on the lesson card:

- The card shows the chance of rain for the lesson's time (Decided, 8 Dec 2026), as a percentage from OpenWeather's free plan, such as "60% chance of rain" (Decided, 8 Dec 2026; this replaces "NEA's forecast in words for now" of the same day).
- A compact card (Decided, Joshua, 9 Dec 2026, from coaches' feedback that the forecast isn't needed, only whether it will rain): NEA's forecast in words ("Cloudy") is no longer shown, and the icon is always a cloud with rain falling. The chance of rain and the rain check share one line, "25% · no rain in the last hour" (when it rained, "60% · rain in the last hour", in Ink, with the button below). The place is left out of that line because it is on the line above. The lesson's own page keeps the full sentences, "25% chance of rain" and "No rain near Kallang Tennis Centre in the last hour". The status chip ("Confirmed") sits beside the student's name instead of on a row of its own. This replaces the forecast words beside the percentage (Recommended, 9 Dec 2026) and the icon that followed them (Decided, 9 Dec 2026). Since 10 Dec 2026 the backend no longer reads NEA's 2-hour and 24-hour forecasts either; it reads only NEA's rain readings, for the rain check.
- The card shows whether rain fell at the lesson's place in the hour before the lesson starts. When it did, a button sends the student a ready-made message asking whether the conditions are all right and whether the lesson is still on (Decided, 8 Dec 2026).
- When each shows: the chance of rain from 24 hours before the lesson starts, and OpenWeather is asked about a lesson only from then (Decided, 8 Dec 2026; this replaces the 5 days recommended earlier that day). The rain check shows from 1 hour before the start (Recommended) until the lesson ends (Decided, Joshua, 10 Dec 2026; it used to disappear at the start), for example "Rain near Farrer Park Tennis Centre in the last hour" with the button "Ask Marcus about the court".
- Once the lesson has started (Decided, Joshua, 10 Dec 2026): the rain check keeps the result it had at the start, NEA is not asked again for that lesson, and the button to ask the student is gone. Because "the last hour" would no longer be true, the words change (Recommended): "60% · no rain in the hour before" on the card, "No rain near Farrer Park Tennis Centre in the hour before the start" on the lesson's page. When nothing was read before the start (the test site was asleep), no rain check shows.
- Which percentage (Recommended): OpenWeather's forecast comes in 3-hour blocks, so the card shows the highest chance among the blocks the lesson touches. OpenWeather's page doesn't say whether a block's time is where its 3 hours start or end (read 9 Dec 2026), so a block counts when its time is less than 3 hours before the lesson starts or after it ends. NEA's forecast in words sat beside it until 9 Dec 2026 (see "A compact card" above).
- The message (Recommended): the coach sees it before it goes and can change it. The button opens the chat with that student with the message already in the message box, and nothing is sent until the coach sends it: "Hi Marcus, it has rained near Farrer Park Tennis Centre in the last hour. How does the court look? Is our 9:00 am lesson still on?"
- The button only sends the message (Recommended). It doesn't cancel the lesson or report weather; those stay as they are (see Weather).
- What it needs: the lesson's place picked from Google Maps, so it has a map position (see "Lesson places from Google Maps, 8 Dec 2026"); the chat (slice 10), for the message button; NEA's data; and an OpenWeather key, which Joshua creates and adds to the cloud environment's secrets, never to the repo or a chat (the steps are in `docs/deploy/staging.md`, step 6).
- Details settled while building (Recommended, 9 Dec 2026):
  - The chance of rain stays on the card until the lesson ends. The rain check says so when it is dry too, "No rain near Farrer Park Tennis Centre in the last hour", with no button.
  - Which lessons: confirmed lessons and lessons waiting for the student, whose place was picked from Google Maps.
  - Group class cards show rain too (Decided, Joshua, 9 Dec 2026): the chance of rain and the rain check, for a class that is open and whose place was picked from Google Maps, on Home and Schedule. Details (Recommended): the rain check has no message button, because a class has several students and a chat is with one student; the class's own screen doesn't show rain yet.
  - Where: Home, Schedule, the lesson lists and lesson details.
  - Replaced on 9 Dec 2026 by "A compact card" above: the icon beside the forecast followed NEA's words (Decided, Joshua, 9 Dec 2026): a cloud for "Cloudy". Which icon (Recommended): thunderstorm for thundery words; rain for rain, showers or drizzle; fog for haze, mist or fog; wind for windy; a sun behind a cloud for "Partly cloudy"; a cloud for cloudy or overcast; a sun for fair, sunny or warm. A lesson starting from 7 pm to before 7 am gets the night icons instead (a moon, a moon behind a cloud). With only the chance of rain and no words, or words HiCoach doesn't know, the raindrop stays.
  - Rain counts when a station measured any rain at all, more than 0 mm, in one of its 5-minute readings.
  - NEA's 24-hour forecast names five regions and no boundaries. A place belonged to the region whose centre point, as NEA's own feeds give it, is nearest. No longer used: the forecast isn't read since 10 Dec 2026.
  - The backend reads the sources on a timer, every 5 minutes, and keeps the answers, so opening Home never waits for a weather service: OpenWeather for each place with a lesson in the next 24 hours, again every 3 hours; NEA's rain readings every 5 minutes while a lesson starts within the hour. NEA's 2-hour and 24-hour forecasts were read too (every 15 and 30 minutes) until 10 Dec 2026, when they were dropped because nothing shows them. While no lesson with a picked place is within 24 hours, nothing is asked. A lesson card starts the timer's job early when what is kept has fallen behind: a place's chance of rain overdue, or, while a lesson starts within the hour, rain readings not added to for 15 minutes.
  - Old data is not shown: a chance of rain read more than 6 hours ago, or a rain check whose newest reading is more than 15 minutes old, is left off the card.
  - The test site's sample lessons were made before place search, so their places were typed and showed no rain. Since 9 Dec 2026 each deploy puts them on Google Maps (Recommended): the two tennis centres as themselves, and each condo court at its area ("Condo court, East Coast" at East Coast Park), so the forecast is for the right part of Singapore. The words shown stay the same.
  - The test site's server sleeps when nobody uses it, and no timer runs while it sleeps. The first lesson card built after it wakes starts the reading at once. Home loads again by itself every few seconds, for up to half a minute, until the reading is in (10 Dec 2026, after Joshua had to refresh the page to see the forecast); other screens show it the next time they load.
- Credits (Recommended, 9 Dec 2026; where they sit is Joshua's to confirm). Both sources are free for commercial use on the condition that the app credits them where people can see it:
  - OpenWeather: the words "Weather data provided by OpenWeather" in a visible part of the app, with a link to openweathermap.org and OpenWeather's logo ([OpenWeather's questions and answers](https://openweathermap.org/faq), read 9 Dec 2026). Its data is under the Open Database Licence.
  - NEA: a notice that is easy to see, naming the National Environment Agency as the source and linking to the [Singapore Open Data Licence](https://data.gov.sg/open-data-licence) (version 1.0, read 9 Dec 2026). The app must not suggest that NEA endorses HiCoach. The app's notice names only NEA's rainfall dataset, the one HiCoach reads, since the forecasts stopped being read (Decided, Joshua, 10 Dec 2026).
  - In the app: wherever a card shows rain, a small line under the lessons, "Weather data: OpenWeather and NEA", opens a sheet with both credits and the two links. Built 9 Dec 2026 on Home, Schedule and lesson details. OpenWeather's logo was added on 9 Dec 2026 (Joshua agreed to take it from OpenWeather's site): the file is the one openweathermap.org shows in its own header, taken unchanged. Its words are white, so the sheet shows it on a small Ink tile rather than recolouring it (Recommended). OpenWeather's page mentions "branding resources" but doesn't link them (read 9 Dec 2026); the dark-lettered logo on openweather.co.uk says "OpenWeather Solutions", the name of its business service, so it wasn't used.
- Wording (Decided, 8 Dec 2026): the forecast and the rain check may say "rain", because they are about rain itself. Cancellations and reports keep "weather" (Decided, 6 Dec 2026).
- The weather sources (Decided, 8 Dec 2026): OpenWeather's free plan for the chance of rain, and NEA's free data for the rain check and the forecast in words (the words were dropped on 9 Dec 2026, see "A compact card" above). Joshua confirmed the same day that OpenWeather's free plan may be used commercially. What was found that day:
  - NEA's open data on data.gov.sg is free, and its feeds were read on 8 Dec 2026 and were up to date. The licence was read on 9 Dec 2026: the Singapore Open Data Licence, version 1.0, which allows commercial use with a credit (see "Credits" above).
  - Rain readings: 91 weather stations across Singapore, each giving the rain that fell in the last 5 minutes ([data.gov.sg rainfall](https://data.gov.sg/datasets/d_6580738cdd7db79374ed3152159fbd69/view)). The rain check uses the stations nearest the lesson's place (Recommended: any rain in the last hour at a station within 2 km, or at the nearest station when none is that close).
  - Forecasts: a 2-hour forecast for each of 47 areas, updated every 30 minutes, and a 24-hour forecast for the north, south, east, west and centre in blocks of about 6 hours. Both give words ("Thundery Showers", "Partly Cloudy"), never a percentage. A lesson starting within 2 hours used its area's forecast; a later one used its region's forecast for that part of the day. Neither is read since 10 Dec 2026.
  - Other sources that give a chance of rain as a percentage for Singapore, tried or read on 8 Dec 2026:
    - Google's Weather API, on the same Google Maps Platform account as the Maps key: an hourly forecast with a percentage, up to 240 hours ahead for any map position ([Google Weather API](https://developers.google.com/maps/documentation/weather/hourly-forecast)). The first 10,000 requests a month are free; after that US$0.15 for each 1,000 requests up to 100,000 a month, and US$0.12 for each 1,000 from there to 500,000 ([Google's price list](https://developers.google.com/maps/billing-and-pricing/pricing)).
    - OpenWeather (chosen): its free plan, "Free for everyone", allows 60 requests a minute and 1,000,000 a month, and includes a forecast in 3-hour blocks for 5 days, each block with a chance of rain from 0% to 100% ([OpenWeather prices](https://openweathermap.org/price), [5-day forecast](https://openweathermap.org/forecast5)). It also includes an air pollution feed, which could tell a coach about haze later. Asking every 3 hours for each place with a lesson in the next 24 hours, 500 places use at most about 120,000 requests a month, well inside the free amount. Checked at build, 9 Dec 2026: the app must show a credit (see "Credits" above).
    - Open-Meteo: a percentage for Singapore, but free only for non-commercial use; HiCoach would need its paid plan ([Open-Meteo prices](https://open-meteo.com/en/pricing)).
    - Norway's weather service (MET Norway): free for commercial use, but for Singapore it gives the amount of rain, not a percentage ([MET Norway's terms](https://docs.api.met.no/doc/FAQ)).
  - What Google would cost (a forecast, not a quote). The backend would ask once for each lesson place and reuse the answer, so the cost follows the number of places with lessons, not the number of coaches. Whether Google's terms allow reusing an answer for a few hours is still to confirm.
    - Singapore split into about 40 squares of 5 km, each refreshed every 3 hours: about 9,600 requests a month, inside the free 10,000. Cost: nothing.
    - 100 lesson places a day, each refreshed every hour: about 72,000 requests a month. Cost: about US$9.30 a month.
    - 500 lesson places a day, each refreshed every hour: about 360,000 requests a month. Cost: about US$44.70 a month.
  - A caution on any percentage (Recommended): Singapore's rain is mostly sudden local showers, which worldwide forecasts place less well than NEA does. If a percentage is added, NEA's words stay beside it.

Money on the lesson card:

- A lesson paid by card shows the amount, so the coach sees at a glance what they will earn (Decided, 8 Dec 2026). The card shows only what the coach earns after HiCoach's fee, beside a card icon: "You earn S$76.28" (Decided, Joshua, 9 Dec 2026; this replaces "S$80 on Marcus's card · you receive S$76.28"). What the student's card pays is on the lesson's own page.
- A lesson paid from a package shows which part of the package it is and how much is left, presented to motivate the coach: the tenth lesson of ten should feel like a finish line (Decided, 8 Dec 2026).
- How it is presented (Recommended, with the earlier lessons added after Joshua asked about them on 8 Dec 2026). Every lesson of a package shows a progress bar of the package, filled up to and including this lesson. The line under the bar changes as the package goes on. People are moved most by the smaller number, what is done at the start and what is left near the end, so the line always names that one. It counts hours because one credit is one hour and lessons differ in length. For a 10-hour package:
  - The first lesson: "First lesson of Marcus's 10-hour package".
  - The first half: "After this lesson: 3 of 10 hours done".
  - The lesson that reaches the middle: "Halfway through Marcus's package after this lesson".
  - The second half: "3 hours left after this lesson".
  - With 2 hours or less left after this lesson: the same line, with "A good time to offer Marcus the next package" and a button that sends a package link.
  - The last lesson: "Last lesson of Marcus's 10-hour package", with the same button.
  - A "Paid per lesson" package also shows what this lesson puts in the wallet, "S$96.50 to your wallet"; a "Paid upfront" package says "Paid upfront".
  - For a coach finishing their first package: "Finishing this package unlocks Paid upfront" (see Package money).
  - A lesson paid with credit that came from no package, such as credit given back for a card-paid lesson that weather cancelled, says "Paid with 1 h of credit".
- Built with packages and credits (slice 5), except the line for a lesson paid by card, which was built on 9 Dec 2026 after real card charges were (Joshua's go-ahead of that day). Details settled while building it (Recommended):
  - Where: the lesson cards on Home and Schedule, and each request on Requests, so the coach sees what a request is worth before answering it.
  - Which lessons: one still to be taught or answered (waiting for the coach, waiting for the student, or confirmed). Once a lesson is over or cancelled, its own screen says what happened on the card.
  - A lesson partly paid with credit shows the card's part only, "S$40 on Marcus's card · you receive S$37.64". A lesson credit covers in full shows no money line; it shows its package instead (see "Package progress on the lesson card").
  - A weekly request (a series) shows no line yet; its lessons show it once they are made.
  - The card is named after whoever pays: "Lisa's card" for Chloe's lesson.

Earnings dashboard:

- The coach's earnings need more detail, like a dashboard (Decided, 8 Dec 2026). It shows:
  - Monthly averages.
  - Earnings lost to weather and to other reasons, as a graph of the breakdown, with the details behind it.
  - The coach's top students by cancellation rate, by revenue contribution, by time taken to finish packages, and by distance travelled to their lessons.
- Time periods (Decided, 8 Dec 2026): the coach can move through different periods to see how each one went. Recommended: arrows step back and forward a month at a time, and the coach can also choose the last 3 months, the last 12 months, all time, or any calendar year since their first lesson (2026, 2027 and so on; Decided, 8 Dec 2026). Every graph and list on the dashboard follows the period chosen.
- Graphs wherever possible (Decided, 8 Dec 2026): figures are drawn, not only listed. Joshua's example: top students by earnings as a ranked bar graph, or a pie chart to see how earnings are spread. Recommended: ranked bars for each top-students list; a ring chart of the share of earnings, showing the top 5 students and "everyone else"; a line of each month's earnings against the average. Every graph also shows its figures in words and numbers, so nothing depends on colour alone.
- Where it lives (Decided, 8 Dec 2026): Home keeps its short money card (see Payouts and earnings), and tapping it opens "Earnings", the dashboard, which sits with Coach insights. It must be clear that the card can be tapped to see more.
  - Recommended: the card gains one line, the monthly average, and ends with a link in words, "See your earnings and insights", with an arrow. The whole card is the button.
  - On a computer, where there is room, Home shows the dashboard's two main graphs beside the day's lessons (Recommended).
- Basic figures on Home (Decided, 8 Dec 2026): Home itself shows a few figures, and the ones about students and rankings come first. Recommended: a "Your students" card under the money card, with:
  - The top 5 students by earnings this month (3 until 9 Dec 2026), as small ranked bars with each student's amount.
  - Up to two lines the coach can act on, shown only when they apply: "2 packages about to finish" and "3 students haven't booked in 30 days".
  - Tapping the card opens the students part of "Earnings", with the full rankings.
  - Built 8 Dec 2026 (Recommended details): on a phone the card sits under the day's lessons, so the day stays first; on a computer it sits under the money card. A student's earnings are what reached the coach's wallet this calendar month from that student's lessons, after HiCoach's fee, a charged late cancellation included; the same amount ranks by name. Each bar is drawn against the first student's. "Haven't booked in 30 days" counts students who have had a lesson with the coach, whose last lesson started more than 30 days ago and who have nothing booked or requested ahead; it has no upper limit, so a student who left long ago still counts. With nothing to show there is no card.
  - A leaderboard (Decided, Joshua, 9 Dec 2026: "make it look like a leader board with rankings and make it look fun"; the details are Recommended). The top five (Decided, Joshua, 9 Dec 2026: "also have the next 2 top so top 5"; it was three). Each student has their initial wearing their place, the name and amount, and the bar: crowns for the top three, grander by place (Decided, Joshua, 9 Dec 2026: "crowns but different crowns for first second and third place (ranking by grandiose)", approved from a drawn preview; see docs/brand.md, "Design rules"): gold with five points and jewels for the 1st row, silver for the 2nd, bronze for the 3rd, and an iron circlet for the 4th and 5th (Decided, Joshua, 9 Dec 2026: "for 4 and 5 i want there to be like iron circlets"). The crowns go by row even when students tie (Decided, Joshua, 9 Dec 2026: "it should just be a gold silver bronze iron iron even if there are ties"). In words, for screen readers and the line under the top row, students with the same amount still share a place, and the next counts everyone above ("Joint 1st, Joint 1st, Joint 3rd"). The top place sits on an Emerald 50 row, a bolder amount and a line under the name: "S$76.28 ahead of Priya", or "Tied for the top spot" when the first place is shared, or nothing with one student. The bars grow in once when Home opens, and stay still when the phone asks for less motion.
  - Still to come: package money in a student's total and the "packages about to finish" line (with packages), and the tap through to "Earnings" (with the dashboard).
- An earnings trend graph on Home (Decided, Joshua, 9 Dec 2026: "On the home screen, i also want their earnings trend graph. They should be able to choose different time periods"). The details are Recommended:
  - A card of its own, "Your earnings", under "Your students", so the students and rankings stay first (Decided, 8 Dec 2026). On a computer it sits under "Your students" in the right-hand column. It shows once the coach has earned something. The card names what the graph answers: "Month by month" or "Week by week".
  - The periods, as four buttons above the graph: "3 months", week by week; "12 months", month by month, which is what Home opens on; "Year", month by month, which opens on this year, with arrows either side of the year ("‹ 2026 ›") to step through the years the coach has earned in; and "All time", month by month. These match the periods Joshua chose for the dashboard. The period picked stays while the app is open; Home opens on "12 months" again next time.
  - What it counts: what reached the coach's wallet in each week or month, after HiCoach's fee, by when it was earned, as "Month to date" counts it: lesson and cancellation charges, package money, a chargeback taking its amount off. Weeks run Monday to Sunday, in Singapore time.
  - Weeks and months before the coach's first earning are left out, so a new coach's graph doesn't start with empty months. A week or month with nothing earned after that shows S$0.
  - The graph: a line through each week's or month's earnings, in Emerald, with a dashed line for the average. The current week or month is drawn as an open dot and named "so far" ("Dec so far"), because it isn't over.
  - The figures in words above the graph, so nothing depends on the drawing: the total for the period ("S$4,820 in the last 12 months") and the average ("S$402 a month on average"). The average leaves out the week or month that isn't over; with no full week or month yet there is no average and no dashed line.
  - Above the graph, the latest week's or month's figure ("December 2026 so far · S$120"). Touching, dragging across or hovering over the graph shows the figure of the point nearest instead, "November 2026 · S$612". A screen reader reads each point the same way.
  - The scale on the left has two figures, S$0 and a round amount at the top ("S$600", "S$1.2k"). Under the graph, up to about five labels, always the first and the last.
  - The line draws in once when the card appears, and is still when the phone asks for less motion. The area under the line is a flat Emerald 50 tint, not a gradient (docs/brand.md).
  - When the figures can't be loaded, the card says "Couldn't load your earnings." with "Reload"; the rest of Home stays.
  - Tapping through to "Earnings" comes with the dashboard.
  - The figures come from the backend (`GET /api/v1/coach/earnings_trend`).
- Monthly averages (Recommended): the coach's average earnings a month, after HiCoach's fee, over the last 3 and the last 12 full calendar months, with this month shown against it. Months before the coach's first lesson are left out. Hours taught and lessons given get the same averages.
- What a lost lesson is worth (Decided, 8 Dec 2026):
  - Paid by card: what the coach would have received for it, after the fee.
  - Paid with package credit: the package's price minus the fee, divided by the hours in the package, for each hour of the lesson. This is the same value per credit as in Package money: a S$1,000 package of 10 hours is worth S$96.50 an hour, so a lost 90-minute lesson counts as S$144.75.
  - Paid with credit given back for an earlier card-paid lesson (Recommended): the hourly amount the coach received for that earlier lesson.
- The reasons in the breakdown (Recommended): weather (a weather cancellation, or the time not played when weather stops a lesson); the student cancelled in time; a student's holiday; the coach cancelled, including the coach's own holiday; the card hold failed; and a late cancellation the coach waived. A late cancellation or a no-show that is charged is not a loss.
- Weather counts as a loss even though the coach is paid for a card-paid lesson that weather cancels (Recommended): the student gets the time back as credit, so the coach teaches that time again for no new money.
- Each lost lesson counts once, at its own value, even when someone else later books the freed time (Recommended).
- The graph (Recommended): one bar for each of the last 12 months, split by reason in colour, with the month's total. Tapping a month lists its lost lessons: the date, the student, the reason and the amount.
- Top students (Recommended details): ranked bars the coach can switch between the four measures, over the period chosen.
  - Cancellation rate: the share of the student's booked lessons that the student cancelled, with late cancellations counted separately ("3 of 20 cancelled, 1 late"). Weather doesn't count against the student. A student needs 5 booked lessons to be ranked.
  - Revenue contribution: what the coach earned from the student after the fee, and its share of the coach's total ("S$1,240 · 18%").
  - Time taken to finish packages: the days from buying a package to using its last credit, averaged over the student's finished packages, and the pace of the current one ("6 of 10 hours in 5 weeks").
  - Distance travelled (Decided, 8 Dec 2026): the travel distance to each of the student's lessons from the coach's previous lesson. A lesson that starts more than 1 hour after the previous one ended is measured from where the coach's trips start (the Coach set-up setting), and so is the first lesson of a day. Only trips to lessons count; the trip home after the last lesson does not. Recommended: the distance is the same Google Maps travel distance used for distance surcharges, worked out once when the lesson ends and kept.
- More on the dashboard (Decided, 8 Dec 2026: Joshua accepted all eight of Claude's suggestions; the details are Recommended):
  - Real hourly earnings: what the coach earned divided by the hours taught plus the travel time, for each student and each place, so the coach sees which lessons are worth the trip. Travel time is Google Maps' time for the same trips the distances use.
  - Packages about to finish: students with 2 hours or less left, each with a button to send a package link; and how many finished packages were followed by a new one within 30 days.
  - Credits expiring soon: students whose credits run out in the next 30 days, each with the date and a button that opens the chat.
  - Busy and empty hours: a grid of the week, each open hour shaded by how often it was booked in the period.
  - Next month's forecast: the earnings expected from recurring lessons and lessons already booked, minus the lessons students' known holidays will cancel.
  - Weather patterns: the lessons and earnings lost to weather by time of day and by month.
  - New and returning students: how many of each a month, and how many profile views turned into requests and then into bookings.
  - Yearly income statement: a download of the calendar year's earnings after the fee, month by month, for the coach's tax filing, as a PDF and as a spreadsheet file.
- The figures come from the backend; the app never works them out.
- What it needs: real charges (slice 4), packages and credits (slice 5), and lesson places from Google Maps for the distances. It is built with Coach insights (slice 12).

### Lesson places from Google Maps, 8 Dec 2026

The piece of Coach set-up that was waiting for a Google Maps key. A lesson's place is picked from Google's suggestions, so the app knows where it is on the map. The chance of rain on lesson cards, distance surcharges and the distances in "Earnings" all need that position.

The key:

- v2 has its own Google Maps key, "HiCoach v2 server", made by Joshua on 8 Dec 2026 (Decided). It may use only Google's place search (Places API) and travel distance (Routes API), and it is kept in the cloud environment's secrets, never in the repo or a chat (the steps are in `docs/deploy/staging.md`, step 8).
- The live app's key, "HiCoach Maps", is left alone (Decided, 8 Dec 2026). It sits inside an app people download, so it can be copied out of it, and its limits are set for the phone apps.
- The app never holds a key (Decided, 8 Dec 2026): the app asks the backend, and the backend asks Google.

Picking a place:

- Wherever a place is typed today, it is searched instead (Recommended): the "New lesson" form, "Edit details" on a lesson, the group class form, the lesson link page when the coach left the place to the student, and "Where your trips start" in the coach's settings. "Where your trips start" was built on 9 Dec 2026 (Recommended details): like a lesson's place it must be picked from the suggestions while place search works, because distances are measured from its position; a start typed before this was built keeps its words until the coach changes it; the box there has no "Court or meeting point" line and does not offer the coach's last lesson places. The lesson link page for students is still to do.
- How the search works (Recommended):
  - Before anything is typed, the box lists the last 5 places the coach used, so a coach who teaches at the same courts never searches.
  - From the third letter, Google's suggestions show under the box, each with its name and address: "Kallang Tennis Centre · 52 Stadium Rd". A postal code works too.
  - Suggestions are for Singapore only for now.
  - Picking one fills the box and saves the place with its position.
  - The words "Google Maps" show under the suggestions, which Google's rules ask for when its results are not on a Google map.
- A new place must be picked from the suggestions; it can't only be typed (Decided, Joshua, 8 Dec 2026; answers decision 23). A second, optional line, "Court or meeting point" (up to 60 characters), takes what Google can't know: "Court 3" or "Meet at the lobby". The reason is the distance surcharge: it is money worked out from the place's position, and a place that is only typed has none, so a student choosing the place could type it and pay no surcharge.
- While place search isn't working (Google can't be reached, or a server has no key), a place can be typed as before, so a lesson can still be set up (Recommended). It has no position until the coach next changes it.
- Places typed before this was built keep their words and have no position (Recommended). Their lessons show no chance of rain and no distance. When the coach next changes such a place, it is searched like any other.
- A lesson with a position gets "Open in Google Maps" on its screen, which opens the Google Maps app at that place for directions (Recommended). It costs nothing.
- The app draws no map of its own in this piece (Recommended).

What is kept, under Google's rules (read on 8 Dec 2026):

- Google's ID for the place: kept for as long as needed. Google allows this without limit.
- The name and address the person picked: kept with the lesson, as the words shown for its place.
- The position (latitude and longitude): Google allows it to be kept for up to 30 days. After that the backend asks Google for it again, using the place's ID, the next time a lesson there needs it.
- Still to read before launch: Google's Service Specific Terms, which its policy page points to for what else may be kept and for how long.

What it costs (a forecast, not a quote; Google's price list read on 8 Dec 2026):

- Each month Google gives 10,000 suggestion requests and 10,000 place look-ups free. A suggestion request is one set of suggestions as the person types; a search uses about 5. A place look-up is the one request for the position when a place is picked.
- Up to about 2,000 searches a month: nothing.
- After that, about US$0.014 for each search (US$2.83 for each 1,000 suggestion requests). 5,000 searches a month is about US$42; 10,000 is about US$113. Place look-ups stay inside their free 10,000 until far later (US$5.00 for each 1,000 after it).
- To keep it low (Recommended): the list of recent places, no request before the third letter, and a short pause after the last letter before asking.
- Travel distances, for surcharges and "Earnings": 10,000 free each month, then US$5.00 for each 1,000. One distance is worked out when a lesson's place is set or changed, and kept.

Limits (Recommended): only a signed-in person can search, and no more than 30 suggestion requests a minute each, so nobody can run up Google's bill.

Not in this piece:

- Adding the distance surcharge to prices. It changes what the student's card is held for, so it is built with payments. (Built 9 Dec 2026 for places the coach picks: see "Distance surcharges".)
- The chance of rain and the rain check on lesson cards. They are built straight after this piece, on the positions it saves.
- Distance travelled and real hourly earnings in "Earnings".

### Chat, 8 Dec 2026

Joshua's answers to the slice 10 questions (plan `docs/superpowers/plans/2026-12-08-slice-10-chat.md`).

- Where students chat until their app is built (Decided): a simple chat page at `hicoach.app`, with the same Google or Apple sign-in as a lesson link. It opens from "Message Daniel" on the lesson link page and on the coach's booking page.
- Who chats with whom (Decided): a coach chats with the person who books and pays. That is the student, or the parent when the lesson is for a child: one chat with Lisa, not one for each child. There is one chat for each coach and person, whatever the number of lessons. A coach can start a chat with anyone who has a lesson, a lesson link or credits with them and has signed in at least once. A student can start one with a coach whose lesson link or booking page they have opened while signed in, so they can ask a question before booking.
- Cards (Decided), two for now:
  - A lesson card: from a chat the coach taps "New lesson" and fills in the usual form; it lands in the chat as a card with the time, place and price and a "Confirm" button for the student. Afterwards the card shows "Confirmed" or "No longer open".
  - A booking page card: "Book a lesson with Daniel", which opens the coach's booking page. The page becomes the schedule to book from when the student's booking page is built (slice 7), with no change to the card.
  - Details of the cards (Recommended): a lesson card is for the person in the chat and only they can confirm it, so the form's student list shows the people they book for (themselves, their children) and "Someone new". The form picks the student for the coach when there is nothing to choose (Decided, Joshua, 9 Dec 2026: a lesson sent from a student's chat should start with that student; how, Recommended): when the person books for one student only, that student is picked; when they book for nobody yet, "Someone new" is picked; when they book for several (themselves and a child, or two children) nobody is picked, so a lesson is never sent for the wrong child by default. "Change" still shows the list. A weekly lesson is one card. A group class isn't sent as a card. In the coach's app the card shows the title, the time, the place and the price, then "Waiting for Lisa to confirm", "Confirmed" or "No longer open", and tapping it opens the lesson. The chat list shows a card as "Lesson: Wed 16 Dec, 8:00 am" or "Booking page".
- No photos or videos in chat (Decided, Joshua: to keep the cost low). Messages are text and cards only, and HiCoach stores no chat photos or videos. Instead the chat has a button, "Send a photo or video on WhatsApp", which opens the other person's WhatsApp chat directly (a `wa.me` link with their number), so the coach's technique clip goes there. This replaces "with media" in the roadmap's line for chat.
- WhatsApp numbers (Decided): the button needs both people's numbers, so a number is part of signing up and is not optional.
  - Coaches give theirs in the coach app straight after signing in, before anything else: "Your WhatsApp number". A coach who signed up before this is asked the next time they open the app. They can change it in "Your profile and settings".
  - Students give theirs on the student web pages straight after signing in, before a lesson link or class can be confirmed. For a child's lesson it is the parent's number, since the parent is the one who signs in.
  - A Singapore number is typed as its 8 digits ("9123 4567"); a number from another country is typed with its country code ("+60 12 345 6789"). There is no SMS code to prove it: the app only checks that it looks like a real number.
  - Who sees a coach's number: students who have a lesson, a lesson link or a chat with that coach, and HiCoach staff. It is not on the public booking page.
  - Who sees a student's number: coaches the student has a lesson or a chat with, and HiCoach staff.
  - The privacy policy says this.
  - The sample data on the test site has no numbers: a made-up number could open a stranger's WhatsApp chat.
- "Seen" (Decided): each side sees "Seen" under their last message once the other has read it. There is no "typing…" sign, which costs server traffic for little gain.
- Hearing about a new message before notifications are built (Decided): the Messages tab and Home show the unread count, updated whenever the app is opened or brought back to the front, and at once while the chat screen is open. Push and email come with notifications (slice 8).
- Deleting, reporting and blocking (Decided): nobody can delete a message, since chat is evidence in a dispute. "Report" sends the chat to HiCoach (shown in the admin panel) and "Block" stops that person's messages; a block doesn't change lessons already booked. Both are built with the chat, as Apple's App Store rules ask for them.
  - How Report works (Recommended): "Report this chat" is in the chat's menu, for the coach and the student alike. It asks "What happened?" (needed, up to 500 characters) and sends that to HiCoach with the chat. The person reads "Sent to HiCoach. We'll look at this chat." The other person isn't told, and reporting doesn't block.
  - How Block works (Recommended): "Block Lisa" is in the same menu, for the coach and the student alike. While a block is on, neither of the two can send a message or a card in that chat; HiCoach staff still can. The one who blocked sees "You blocked Lisa" with "Unblock", and is the only one who can lift it; the other sees "You can't send messages in this chat." Lessons already booked, and lesson cards and links already sent, carry on as before. HiCoach can see who blocked whom and when.
- HiCoach staff in a chat (Decided): from the admin panel, staff can read every chat and can send a message into a coach's chat with a student. The message appears in the same chat; the coach and the student both see it labelled "HiCoach", never as the coach's own, and the server records which staff member sent it. A HiCoach message is not a reply from the coach: it doesn't count toward the coach's response time and doesn't take the chat off the "not answering" list. The admin screens come with the admin panel (slice 13); the chat is built now so that it can hold staff messages.
- The coach's response time (Decided):
  - What is timed: from a student's message to the coach's next reply. When the student sends several messages in a row, the clock starts at the first.
  - Only messages the coach replied to count, over the last 30 days.
  - The hours from 10 pm to 10 am Singapore time aren't counted. A message at 11 pm answered at 10:30 am took 30 minutes; one at 9:30 pm answered at 10:15 am took 45 minutes.
  - The figure is the coach's typical reply, the middle one when their reply times are put in order (the median), not a strict average, so one slow weekend doesn't spoil it. It reads "Usually replies within 1 hour".
  - The steps (Recommended): the typical time is rounded up to 15 minutes, 30 minutes, 1 hour, 2 hours, 4 hours, 8 hours or 1 day; anything longer reads "Usually replies in more than a day". A day here is the 12 counted hours of one day, 10 am to 10 pm.
  - A reply sent during the hours that aren't counted adds no time: a message at 8:30 am answered at 8:45 am took no time at all.
  - Where it shows: to students on the coach's booking page and at the top of the chat; to the coach in "Your profile and settings". It shows only once the coach has at least 5 timed replies.
- Coaches who aren't answering (Decided; answers open decision 6): a student's message with no reply from the coach after 24 hours puts the chat on the admin panel's "not answering" list, for staff to judge. Nothing about it is shown to students. The coach doesn't need to have the last word in a chat: only a student's message left 24 hours without any reply is listed.
- Usual defaults (Recommended, taken without a question): a message is up to 2,000 characters; messages are never edited.
- The student's chat page (Recommended):
  - Its address is `hicoach.app/chat/` plus the coach's booking page name, for example `hicoach.app/chat/daniel-reyes`: one page for each coach. "Message Daniel" on a lesson link and on the booking page opens it. A coach who opens their own is told to answer in the coach app.
  - Anyone signed in, with their WhatsApp number given, can write to the coach there. The chat starts with their first message, so a coach's Messages list never holds an empty chat.
  - It shows the coach's name and "Usually replies within 1 hour" (once there is a figure), the messages by day with "Seen" under the student's last message once the coach has read it, HiCoach's messages by name, and the cards.
  - A lesson card's "Confirm" opens the lesson link page, which shows the full details and what will be paid; the student confirms there. Afterwards the card reads "Confirmed" with "See the lesson", or "No longer open". A booking page card has "Open booking page".
  - "Send a photo or video on WhatsApp" opens the coach's WhatsApp chat. It shows only to someone who has a chat, a lesson or a lesson link with the coach, since a coach's number is for those people.
  - "Report or block" sits under the messages: the same Report (what happened, up to 500 characters) and Block as in the coach's app.
  - The page updates by itself while it is open: a new message, "Seen" and a block show without reloading. If the live connection can't be made, it checks every 20 seconds instead.
  - Older messages load 30 at a time with "Earlier messages".

### Payments: HiCoach as the coaches' business tool, 8 Dec 2026

Joshua's words when asked how payments are to be built: "Build the payments as a payment facilitator", and then "HiCoach will be the business tool for these individual coaches".

What it means:

- Each coach is an individual running their own coaching business (Decided, 8 Dec 2026). The coach sells the lessons and sets the prices, and the students are the coach's customers. HiCoach is the tool the coach runs that business with: bookings, the schedule, chat and taking payment. HiCoach is not the seller of the lessons and coaches are not its contractors, so of the two roles in Payouts and earnings, HiCoach is not "the seller".
- Payment facilitator (Decided, 8 Dec 2026): HiCoach takes card and PayNow payments for the coaches under its own Airwallex account, keeps its fee and pays each coach what they earned. "Payment facilitator" is the card networks' name for a business that takes payments for other businesses in this way. The money moves as decided on 7 Dec: into HiCoach's Airwallex account, a wallet for each coach in HiCoach's records, payouts on Sundays.
- The fee is unchanged: 3.4% + S$1 on each payment is what the coach pays for the tool.
- Building before the lawyer answers (Recommended: Claude's reading of "Build the payments", for Joshua to correct). The 7 Dec condition said a lawyer confirms the setup before the payments slice is built. Joshua has now said to build it, so it is built and tried on the test site, where only Airwallex's test cards work and no real money moves. The lawyer's confirmation is needed before any real payment is taken. The question for the lawyer becomes: may HiCoach take payments for individual coaches as their payment facilitator, holding what it owes them until Sunday, without a licence under the Payment Services Act, or which licence or exemption does it need; and what must the terms say.
- What Airwallex needs from each coach (Open, for Airwallex to answer). Airwallex's documentation shows three setups for a business that takes payments for others. In the first, HiCoach's own account pays coaches' bank accounts, and a coach gives only a bank account; this is the 7 Dec setup. In the second, each coach is registered with Airwallex as a "seller" under HiCoach, which asks for a business registration number, and most coaches are individuals without one. In the third, each coach has a "ledger account", for which the coach gives their legal name, date of birth and an identity document number, and is paid only to a bank account in their own name. Until Airwallex says which applies, a coach gives a bank account only (Recommended).
- Sending the Sunday payouts (Recommended): slice 4 builds the wallet, withdrawals and the Sunday list. The transfer out of Airwallex is sent once the admin panel (slice 13) lets Joshua approve the list, as decided on 7 Dec. Decided 9 Dec 2026: approving sends the transfers automatically, and the coach's bank account is kept with Airwallex only (Payouts and earnings).

Saving a card, the first piece built (Recommended details, 8 Dec 2026):

- A student or parent adds their card on "Your card", `hicoach.app/account/card`. A lesson link page sends them there before they can confirm, when part of the lesson is paid by card, and brings them back afterwards.
- The card number is typed into Airwallex's own form on that page and goes straight to Airwallex. HiCoach's servers never receive it. HiCoach keeps the card's brand, last 4 digits and expiry, to show "Visa ending 4242", and Airwallex's permission to charge the card later.
- Adding a card takes nothing from it: Airwallex checks the card with a zero-amount check, and the bank's 3-D Secure step runs then if the bank asks for it.
- One card per login. Adding another replaces it, and HiCoach's permission to charge the old card is ended with Airwallex. A card can be replaced but not removed, so a booked lesson always has a card behind it.
- A card that has passed its expiry month counts as no card.
- Airwallex is told only HiCoach's own id for the login: no name, email address or phone number.
- Before HiCoach keeps a card it asks Airwallex itself whether the card passed, and never takes the browser's word for it.
- Payments are off until Airwallex's keys are set (`docs/deploy/staging.md`). While they are off, lesson links are confirmed without a card, as before. Airwallex's test environment is used unless the live setting is turned on, so a missing setting can never charge a real card.
- The Wallet tab (Recommended details, 8 Dec 2026). It shows the available amount, the pending amount with a line for each day money becomes available, the withdraw button, and the latest withdrawals and earnings. A withdrawal takes everything available: there is no amount to type, because there is no minimum and no fee, so nothing is gained by leaving money behind. A package credit used for a lesson is pending like a lesson charge, until 48 hours after that lesson's end. A charged cancellation is pending until 48 hours after the end time the lesson would have had. A withdrawal can't be taken back once made. Until coaches can add a bank account and payouts are sent, the tab says that no money is sent on the test site (since 9 Dec 2026 only where payments are off; where they are on, the tab shows the coach's bank account, or asks for one). In the app (built 8 Dec 2026): the available amount leads the screen's dark area with the pending amount beside it; the button names the amount ("Withdraw S$1,409.72") and asks once before it withdraws, because a withdrawal can't be taken back; money asked for and not yet paid shows as one line ("S$1,409.72 is to be paid on Sun 13 Dec."); Home's "Withdraw" opens the Wallet tab; a wallet that has never held anything says what will show there instead of a row of zeros.
- Holding the card for a lesson (Recommended details, 8 Dec 2026; the rules are in Charging and credits). The part credits don't cover is held on the payer's saved card 6 days before the lesson, by a check that runs every 5 minutes; a lesson link for a lesson nearer than that holds it at the moment the student confirms, before anything is confirmed, so a declined card books nothing and the student is told to change their card. A hold placed later that the bank declines cancels the lesson with the reason "failed hold": nothing is charged, the coach gets no penalty point, and the student and the coach are both told. The third failed hold of a series, counted over the whole series, ends it, and its later lessons are cancelled. The bank or card saying no is a failed hold at once; if Airwallex can't be reached or answers anything else, the lesson stays and the hold is tried again every 5 minutes, until the deadline in the next point. A lesson whose payer was never set up to pay by card, because it was booked before payments were turned on, is left as it is and gets no hold. A card that has expired since booking is still tried, so the bank's answer decides. When a lesson is cancelled without a charge, its hold is released within 5 minutes; a cancellation that is charged keeps its hold for the charge. If the bank wants the student to approve the hold (3-D Secure): on a lesson link the student is taken to the page where they approve it, then confirms; for a hold placed later the lesson stays and waits, until the deadline in the next point, for the student to approve it there (see "Approving a payment with the bank"). Card statements say "HICOACH".
- No lesson without its money held (Decided by Joshua, 8 Dec 2026: a card declined after the lesson has happened must never happen, "the card amount should be held which means that it should not decline"; the details here are Recommended). Every lesson with a part to pay by card must have that part held by its deadline: 24 hours before it starts, or the moment the student's free cancellation ends if that is earlier (a coach with a 48 or 72-hour window), so a late cancellation that is charged always has a hold to charge. The 24 hours match the rule already decided for cards that don't transfer, and give the coach a day's notice. A lesson still without its hold at the deadline is cancelled exactly like a declined card: reason "failed hold", nothing charged, no penalty point, the student and the coach both told, and it counts towards the 3 failed holds that end a series. This covers every reason: the bank wants an approval the student hasn't given, Airwallex couldn't be reached for days, the card's saved permission stopped working, or there is no card. A hold is also kept good: if a lesson is moved to more than 6 days after its hold was placed (most cards drop a hold after 7 days), or comes to cost more than was held, the old hold is released and a new one is placed by the usual rule, and a new hold that fails cancels the lesson like any other. The old hold is released first, so the student never has the price blocked twice. A lesson booked through a lesson link nearer than the deadline is not affected: its hold is placed before it is confirmed. Not covered: a lesson whose payer was never set up to pay by card (only lessons booked before payments were turned on, as on the test site; real students moved from the old app follow "Cards that don't transfer"), and group classes, which have no card payment yet. What is left that the app can't rule out: a bank taking back a hold it had granted, which card rules don't normally allow, and the holds check itself not running for a whole day; the charge is then tried at the lesson's end as a last resort, and a decline there is recorded as an error for HiCoach to follow up, with no earning for the coach until the money arrives.
  - When the hold check stops (Decided, Joshua, 9 Dec 2026): a lesson can end up unpaid only when the check that places holds isn't running, so while payments are on, every admin page shows a red line once it hasn't finished a run for 30 minutes: "Card holds last checked 2 h ago: lessons may go unheld.", or "Card holds haven't been checked yet: lessons may go unheld." before its first run. Recommended details: every staff member sees it; nothing is emailed yet.
- Charging a lesson (Recommended details, 8 Dec 2026; the rules are in Charging and credits). A check that runs every 5 minutes takes the charge from the hold once a lesson's end time has passed, and the lesson becomes completed; the amount is the part credits don't cover, never more than was held. A cancellation that is charged (weather, or the student cancelling inside the coach's window) is charged from its hold the same way. With each charge the coach's earning is recorded: the charge less HiCoach's fee, for example S$76.28 from a S$80 lesson. It shows in the wallet at once as pending, and becomes available 48 hours after the lesson's end. Every lesson that goes ahead has its hold (see "No lesson without its money held"), so the charge can't be declined; holding at the end is only the last resort for a lesson that still got there with none. If Airwallex can't be reached at the end, the lesson waits and is tried again 5 minutes later. A lesson paid wholly with credits, or whose payer has never saved a card, becomes completed with no charge; the earning for credits used comes with the credits slice. Open decision 22 was answered on 8 Dec 2026: this must never happen, so a lesson without its hold is cancelled a day before (see "No lesson without its money held"). If it still happens, the lesson is unpaid (see "A lesson that is still unpaid").
- A lesson that is still unpaid (Decided by Joshua, 9 Dec 2026: HiCoach's admin is told, the student can't book again until it is paid, and the coach is paid once the money arrives; the details here are Recommended). This is the safety net behind "No lesson without its money held", for a lesson that still reached its end with no hold (for example the holds check had stopped running for a day) and whose card then said no, or whose bank wanted an approval. It should be rare.
  - The lesson is completed and recorded as unpaid: who owes, how much (the part credits don't cover, for example S$80) and why.
  - HiCoach's admin is told in the admin panel: an "Unpaid" page lists every lesson owed, with the student, the coach, the amount and the reason, and the link in the bar shows how many, for example "Unpaid (1)". No email or phone alert is sent yet.
  - The student (the payer) gets a notification and can't confirm a lesson link while anything is owed: the link's page says a lesson isn't paid for yet, with a button to "Your card". Lessons they have already booked stay, and are held and charged by the usual rules. Booking in the student app and joining a group class follow the same block when those are built to take card payments.
  - Paying: "Your card" shows what is owed, for example "S$80 for your lesson on Thu 10 Dec, 10:00 am isn't paid: your card was declined." "Pay S$80 now" tries the saved card again, and adding a different card pays it at once (the page then no longer says "Nothing is taken when you add a card"). HiCoach doesn't try the card again on its own: a bank treats repeated tries on a declined card badly.
  - The coach's earning is recorded when the money arrives, the charge less HiCoach's fee as usual. The 48 hours count from the lesson's end, so money that arrives later than that is available at once. Until then the coach's wallet shows nothing for the lesson; the coach's lesson screen says why (see "The coach's lesson screen and the card"), and the wallet itself doesn't yet.
  - If the bank wants to approve the payment with the student, "Pay now" takes them to the page where they approve it, and the owed line has a link to it (see "Approving a payment with the bank"). Not covered yet: staff can't mark a lesson as paid or write it off from the admin panel (built 9 Dec 2026, below).
  - Settling it from the admin panel (Decided, Joshua, 9 Dec 2026). There is no write-off. Example: Mei teaches Daniel an S$80 lesson, nothing was held, and his card is declined at the end. The Unpaid page has three buttons:
    - "HiCoach pays the coach": HiCoach's hold check failed, not Mei, so HiCoach pays her usual earning now (S$80 less HiCoach's fee, S$76.28). Daniel still owes and still can't book; what he pays later is HiCoach's, and Mei isn't paid twice.
    - "Paid to HiCoach": Daniel paid HiCoach another way, for example by PayNow. Mei gets her usual earning, unless HiCoach paid her already. Daniel can book again.
    - "Paid the coach directly": Daniel gave Mei the S$80 in cash. HiCoach pays Mei nothing for it and takes no fee. Daniel can book again. Once HiCoach has paid Mei this button is gone: the cash is then HiCoach's, so Mei passes it on and staff mark it paid to HiCoach.
  - Recommended details, 9 Dec 2026: only staff named to approve payouts can use the three buttons, since each changes what a coach is paid; other staff see the page. Each button asks to confirm. Marking a lesson paid first lets go of a hold or a bank approval still open for it, so the card isn't charged as well. The coach's lesson screen says "Daniel hasn't paid for this lesson yet. HiCoach has paid you for it.", "S$80 paid to HiCoach" or "S$80 paid to you directly". Neither the coach nor the student is sent a notification about it yet.
  - Decided by Joshua the same day, to build next as its own piece: every admin page warns staff when the hold check hasn't run for 30 minutes ("Card holds last checked 2 h ago: lessons may go unheld."), since that is the only way a lesson can end up unpaid.
- Airwallex's messages to HiCoach (Recommended details, 9 Dec 2026). Airwallex tells HiCoach when something changes on its side by sending a signed message (a webhook) to an address on HiCoach's backend. HiCoach reads a message only if its signature is right and it is less than 5 minutes old, and then asks Airwallex itself what is true, so a message that is copied, repeated, late or out of order does no harm. Three things are acted on here (a disputed payment is in "Chargebacks in the app"):
  - A hold. If Airwallex says a hold is gone (most cards drop one after 7 days, and a bank can drop one sooner), it is recorded as released, and the usual check places a new hold within 5 minutes; if that one fails the lesson is cancelled like any failed hold. If Airwallex says a hold HiCoach was still waiting on is now held, or now needs the student's approval, that is recorded. If Airwallex still holds money for a hold HiCoach had let go, it is let go there too, so a student's money isn't blocked for nothing.
  - A saved card. If Airwallex says a card's permission has ended (the bank or the card network can end it), the card stops being the student's card: they are asked to add a card when they next book, and a lesson of theirs that then gets no hold is cancelled by the usual rule. The student isn't sent a notification about the card yet.
  - A payout to a coach (9 Dec 2026). When Airwallex says a transfer has moved on, HiCoach asks where it stands: paid, failed with Airwallex's reason, or still on its way. The payout and the coach's withdrawal follow, and the coach is told when it is paid or has failed.
  - Charges are never made or undone because of a message. Until the message secret is stored for the test site (`docs/deploy/staging.md`, step 9), the address isn't there and everything works as before.
- Approving a payment with the bank (Recommended details, 9 Dec 2026; the rule is 3-D Secure in Fees and payments: it runs "whenever the bank asks for it on a later payment"). A hold HiCoach asks for while the student is away can come back with the bank wanting the student's approval, for example a code sent to their phone. Only the student can give it, so there is a page for it: "Approve your payment", at hicoach.app/account/pay/ followed by the lesson.
  - What the page does: it shows the lesson and the amount, and "Approve with your bank" opens Airwallex's own payment form. The student picks their card there and answers their bank. This is a fresh payment for the same lesson and amount; the earlier try is let go first, so the price is never asked for twice. HiCoach's server never sees a card number, and it believes the approval only after asking Airwallex itself whether the amount is held.
  - A hold placed 6 days before the lesson: the student gets one notification, with the time to approve by, and their lesson's page on the student home shows "Your bank wants to approve the payment for this lesson. Approve it by Mon 14 Dec, 10:00 am, or the lesson is cancelled." with a button to the page. The time is the deadline already decided: 24 hours before the lesson, or when free cancellation ends if that is earlier. Not approved by then, the lesson is cancelled as a failed hold. No email or phone message is sent yet, so until notifications reach students outside the site they only see this when they open it.
  - A lesson link: if the bank wants an approval when the student confirms, they are taken to the page, approve, and are brought back to the link to confirm. A new student has to type their name or the place again.
  - A lesson that is still unpaid: approving pays for it at once, and the coach's earning is recorded then.
  - The amount is held, not taken, except for an unpaid lesson. Only the person who pays for the lesson, or who may confirm its lesson link, can open the page; for anyone else it isn't there.
  - Not covered: Airwallex's form may let the student type a different card. The hold is then on that card, while "Your card" still shows the saved one; later lessons still use the saved card.
- The coach's lesson screen and the card (Recommended details, 9 Dec 2026). While card payments are on, "Price and payment" on the coach's lesson screen says what has really happened on the student's card, read from the payment's record, with a second sentence under it when there is more to say. Until payments are on it keeps saying what the rules would do ("S$80 on James's card", then "S$80 charged to James's card"), as before. For a lesson at S$80 paid by James's card:
  - More than 6 days away: "S$80 on James's card", and under it "The card is held from Wed 16 Dec, 6 days before the lesson."
  - Held: "S$80 held on James's card". With part paid by credit: "30 min of credit reserved, S$40 held on James's card". If what is held is less than the lesson now costs, the line names what is held; the hold is replaced within minutes.
  - Due and not held yet (Airwallex couldn't be reached, or James has removed his card): "S$80 on James's card", and under it "The card isn't held yet. HiCoach keeps trying, and if it still isn't held by Mon 14 Dec, 10:00 am, the lesson is cancelled."
  - The bank wants James to approve the hold: "S$80 on James's card", and under it "James's bank wants James to approve the payment. If it isn't approved by Mon 14 Dec, 10:00 am, the lesson is cancelled."
  - The lesson has ended (or was cancelled with a charge) and the charge is a few minutes away: "S$80 held on James's card", and under it "It's charged within a few minutes."
  - Charged: "S$80 charged to James's card", naming the amount really taken.
  - Unpaid: "S$80 not paid yet", and under it "James's card was declined when the lesson ended. James can't book again until it's paid, and you're paid once the money arrives." (or "James's bank wanted James to approve the payment. ..."). Once James pays it reads "S$80 charged to James's card".
  - Cancelled because the hold failed: "Nothing charged to James's card", and under it "The lesson was cancelled because James's card couldn't be held."
  - Cancelled without a charge, declined or lapsed: "Nothing charged to James's card", as before.
  - A student who booked before payments were turned on and has never saved a card: "S$80 on James's card", and under it "James hasn't saved a card with HiCoach, so HiCoach won't take this payment." After the lesson: "Nothing charged to James's card".
  - A lesson paid by credit alone reads as before. Not covered yet: the lesson cards on Home and Schedule, the wallet, and the sentences on the cancel and reschedule sheets don't show these states.
- Chargebacks in the app (Recommended details, 9 Dec 2026; the rules are in Chargebacks: the coach pays, the amount is recovered from the coach's next payouts, and a balance below zero pauses payouts). A chargeback is a student asking their bank to take a card payment back. Airwallex tells HiCoach with a message each time a dispute starts or moves on, and HiCoach then asks Airwallex what is true and records it.
  - What comes off the wallet: the disputed amount, for example the whole S$80 of an S$80 lesson (the coach received S$76.28 of it). Decided by Joshua, 9 Dec 2026: the full S$80 the bank takes back, not the S$76.28 the coach received. No dispute fee is passed on; Airwallex's fee for a chargeback isn't known yet (open decision 2).
  - When: while the student's bank has the money. That is from the moment the dispute becomes a chargeback, or the moment HiCoach gives up a dispute before that. A bank that only asks for information takes nothing. If the dispute is won, or the bank drops it, the amount goes back into the wallet; if the bank then takes it further, it comes off again.
  - How it is recovered: the amount counts against the wallet at once, without the 48-hour wait. If the wallet then has less than nothing, a withdrawal the coach has asked for and that isn't paid yet is made smaller first, the latest first, and says so: "To be paid on Sun 13 Dec, less S$80 for a disputed payment". A withdrawal that is used up completely is removed. If that still isn't enough, the wallet is below zero: it shows "You owe S$30 for a disputed payment. It comes off your next earnings, and you can withdraw again once it's cleared.", and nothing can be withdrawn until new earnings make it up.
  - The coach is told each time money moves, with a notification, and sees it in three places: the wallet's list ("Disputed payment, Sarah Koh", -S$80, and "Disputed payment returned, Sarah Koh"), and under "Price and payment" on the lesson's screen: "Sarah's bank is asking about this payment. HiCoach is answering, and nothing has come off your wallet.", "Sarah disputed this payment and the bank took it back. S$80 is off your wallet, and goes back if the dispute is won.", the same without the last part once it is lost, or "Sarah disputed this payment and the bank gave it back. S$80 is back in your wallet."
  - HiCoach's staff see every dispute on a "Disputes" page in the admin panel: the lesson, who paid, the coach, the amount, the bank's reason, where it stands, the date to answer by and Airwallex's id for it. The link in the bar counts those needing an answer, for example "Disputes (1)". Staff answer in Airwallex's own web app with the lesson's evidence.
  - Not covered yet: the admin page doesn't gather a lesson's evidence into one file; nothing happens to the student's account (they can still book); no email or phone alert is sent to staff or the coach; a dispute of a package purchase waits for packages (slice 5); and money already sent to a coach's bank before the dispute can only be recovered from later earnings.
- Singapore cards only (Decided by Joshua, 9 Dec 2026: "only domestic cards can be used"; the details here are Recommended). HiCoach takes a card only if it was issued in Singapore, whatever its brand. Airwallex tells HiCoach the country each card was issued in, and HiCoach checks it in two places:
  - Saving a card on "Your card". A card issued anywhere else isn't saved: the page says "HiCoach only takes cards issued in Singapore. Use a card from a Singapore bank.", the card saved before stays as it was, and the refused card's permission is ended at Airwallex at once. If Airwallex doesn't say where a card was issued, it is refused the same way (Decided by Joshua, 9 Dec 2026: "Yes, refuse it"). The page says "Only cards issued in Singapore are taken." before anything is typed.
  - Approving a payment with the bank. Airwallex's form there lets a student type any card. If the bank approves the payment on a card issued outside Singapore, the amount is let go at once, nothing is taken, and the page says the same sentence; they can try again with a Singapore card. If Airwallex doesn't say where the card was issued, the payment stands only when it was made on the student's saved card, which was checked when it was saved.
  - The check is HiCoach's own. Airwallex's account settings can block a card by its fingerprint, an email, a device or an internet address, not by the country it was issued in (its documentation, read 9 Dec 2026).
  - On the test site: every one of Airwallex's test cards is issued outside Singapore (the "always accepted" Visa is American), so the test site also takes test cards issued in the United States. A test card from another country, for example the JCB `3569 5999 9909 7585` (Thailand), shows the refusal. That setting is ignored when the backend runs with the live keys: the live site takes Singapore cards only.
  - Not covered yet: a card saved before this rule (there are none: payments have never been on); Apple Pay and Google Pay, which must follow the same rule when they are built; students moving from the old app with a card issued elsewhere, who are asked for a Singapore card like anyone with a card that doesn't transfer; and telling a student in advance on the lesson link page.
- The credit a student has (Recommended details, 9 Dec 2026; the rules are in Charging and credits, "What happens to the held amount" and Lesson packages). HiCoach now keeps a record of every batch of credit: whose it is (the login that pays), with which coach, for which sport, how many minutes, when it was added, its last day and where it came from. Nothing can be bought yet: until packages are built, credit only comes from weather and waivers.
  - Booking reserves the lesson's length from the payer's credit with that coach for that sport, the batch that expires soonest first, as far as the credit goes; the card pays the rest. A booking request reserves when it is made, a lesson link when the student confirms it, and each week of a weekly lesson when that week is created, about 4 weeks ahead. A free lesson reserves nothing.
  - A parent's credit pays for any of their children's lessons, and their own, with that coach in that sport.
  - Credit is always used first. The student can't choose to keep it and pay by card.
  - A batch can be booked with until the end of its last day, Singapore time. A lesson booked by then keeps its credit, even when the lesson is later. After that day the credit stops counting; nothing else happens to it.
  - Credit given back for weather or by a waiver lasts 52 weeks from the day it is added. It is for another lesson: it never pays for the lesson it was given for, so a lesson weather stopped is still charged in full.
  - When a coach changes a waiver, that credit changes with it, but never below what the student has already booked with.
  - A lesson that ends uses its credit, and so does a cancellation that is charged. A free cancellation, or a request the coach declines, puts the credit back in the batches it came from, with the last day they always had.
  - At a lesson's end, credit the payer got since booking is used before the card is charged. A hold that then has nothing to charge is let go within 5 minutes. A late cancellation uses the credit reserved for the lesson and the card for the rest: credit got since booking is not added to it.
  - A lesson made longer reserves more credit if there is some; one made shorter gives the rest back.
  - On a lesson link, the page says what the signed-in student's credit covers: "This lesson uses 1 h of your credit with Daniel. Nothing is charged to your card.", or "This lesson uses 30 min of your credit with Daniel. S$40 is held on your card when you confirm." A lesson that credit covers needs no saved card. A weekly lesson always needs one, because the credit runs out and the lessons go on; its page says "Your credit with Daniel is used first."
  - What people see. The coach's lesson screen says, under the payment line, what the payer can still book with: "Lisa has 2 h 30 min of tennis credit left, expires 30 Nov 2027". The student's home says it on the coach's card: "3 h of tennis credit, expires 1 Oct"; when only part of it expires first, "2 h 30 min of tennis credit, 1 h expires 31 Dec". The year is named when it isn't this year.
  - Not covered yet: telling a student their credit is about to expire (the spec doesn't ask for it); the admin panel's list of students with unused credit.
- The packages a coach offers (Recommended details, 9 Dec 2026; the rules are in Lesson packages and Package money). A coach can now add packages from "Rate and packages" in set-up and from "Packages" in Settings. Students buy one through a package link (see "Buying a package" below). Details chosen while building it, for Joshua to change:
  - The coach types the package's price, from S$1.04 to S$1,000 for each of its hours. No discount is required. The app shows what that is an hour beside the coach's rate, "S$750 · S$75 an hour, S$5 less than your rate", and what the coach receives after the fee: "You receive S$723.50 after the S$26.50 fee: S$72.35 for each hour a student uses", or "..., when a student buys it" for a package paid upfront. The coach sees this before saving.
  - Credit lasts 52 weeks unless the coach types another number, from 4 to 104 weeks.
  - A new package is "Paid per lesson" unless the coach picks "Paid upfront". "Paid upfront" can't be picked until HiCoach has verified the coach, or a student has used every hour of credit they bought from the coach in one go. The form says why.
  - A saved package keeps its sport and its hours. The coach can change its price, its weeks and how it is paid, pause it, put it back on offer, and delete it. To sell different hours they add another package.
  - A change is for students who buy from then on. Credit already bought keeps its hours, its last day and its value to the coach. A deleted package can't be bought again; its credit stays.
  - A coach can have up to 20 packages, on offer or paused.
  - A coach who stops teaching a sport has its packages deleted. They can't stop teaching a sport while a student still has credit for it that hasn't expired.
  - The set-up step shows the packages beside the rate once there are some: "S$80 an hour · 2 packages". Packages are optional: the step is done once every sport has a rate.
  - When HiCoach merges two sports, or moves a coach's listing to another sport, in the admin panel, the coach's packages and their students' credit move with it.
  - Not covered yet: packages on the coach's booking page (student side).
- Buying a package (Recommended details, 9 Dec 2026; the rules are in Payment links, Lesson packages and Package money). A coach can now send a package to a student, and the student can buy it.
  - Sending. "Package" on New lesson, beside "Lesson" and "Group class", and "Send a package to a student" in Packages. The coach picks the student, or "New student", and one of their packages that is on offer. The app then shows "Share the link" with a message ready for WhatsApp. The message leaves the price out, because the link always shows the price as it is now.
  - A link is for one student and is bought once. Sent to one of the coach's students, only the login that pays for that student can buy through it. Sent to a new student, whoever signs in first buys it, so the app tells the coach to send it to them alone. Once bought, the link says so. To sell the package again the coach sends a new link.
  - The page, `hicoach.app/p/` and the code, shows the coach, the package, its price and what that is an hour, the last day the credit can be used ("Use it by 11 Dec 2027"), that the credit pays for lessons of any length in that sport with that coach, and that unused credit is lost and can't be refunded.
  - Paying. One click takes the price from the student's saved card. A student with no saved card adds one first and comes back to the page. A declined card buys nothing. When the bank wants to approve the payment with the student, they approve it in Airwallex's form on the same page. A card from outside Singapore typed into that form is let go and buys nothing. A student with a lesson that is still unpaid pays for it first, as before booking.
  - The credit is the student's at once. It lasts the package's weeks from the day it is bought. The student gets the package as it was when they started paying: a change the coach makes a moment later reaches later buyers only.
  - The coach is told that the student bought it (recorded now; sent with notifications).
  - The fee is taken once, on the payment. "Paid upfront": the rest is in the coach's wallet at once and can be withdrawn at once. "Paid per lesson": each lesson's share goes in when the lesson ends, with the rounding already decided, and is pending for that lesson's 48 hours like a lesson charge. A cancellation that is charged uses the credit, so it pays the coach too. The wallet lists these as "Lesson with Lisa, from a package" and "Package paid upfront, Lisa Moh".
  - Credit that expires unused pays the coach the day after its last day; the wallet lists it as "Package credit that expired unused". Credit a booked lesson is holding is not expired, even when the lesson is after the last day. If that lesson is then cancelled free, its credit can't be booked with again and is paid to the coach as expired.
  - Packages in Settings lists the links sent: who each is for, when it was sent and whether it has been bought. The coach can share a link again or cancel it. A cancelled link closes for good. A paused package's links are closed until it is back on offer; a deleted package's links are closed for good.
  - A new student who buys a package joins the coach's Students when they book or confirm their first lesson, because that is when HiCoach learns who the lessons are for. Until then the coach sees them on the link ("Bought Sun 13 Dec for S$750"). The student's own home page lists the coach, with the credit they have, from the moment they buy.
  - A coach can't buy their own package: opening their own link shows them what the student sees.
  - If the student closes the page after their bank approved, Airwallex's message to HiCoach finishes the purchase, and a check every hour does the same if that message is lost. A payment nobody finishes is given up after 2 days, with nothing taken.
  - On a test site with payments off, the student gets the credit without paying, as lessons there are confirmed without paying, and the coach receives nothing for it.
  - Not covered yet: PayNow (the next piece, once it can be tried with the test keys); Apple Pay and Google Pay on the package page (they wait for the same domain registration as for lessons); a student disputing a package payment with their bank (disputes are handled for lesson charges only); buying from the coach's booking page (student side).
- Package progress on the lesson card (Recommended details, 9 Dec 2026; the rules are in "Money on the lesson card"). A lesson that a package pays for now shows the package's progress bar and its line, on Home, Schedule and Requests.
  - What counts as done. The bar is filled with the hours already taught, the hours booked before this lesson, and this lesson. So the bar grows from card to card down the coach's week.
  - Whose package. It is named after whoever paid for it: "Lisa's 10-hour package" on Chloe's lesson, as the card line says "Lisa's card".
  - Lessons that aren't whole hours. Whole hours are written as hours, "3 hours left after this lesson"; anything else as hours and minutes, "2 h 30 min left after this lesson", "After this lesson: 4 h 30 min of 10 hours done".
  - "Halfway" is said only on the lesson that lands exactly on the middle. A lesson that goes past the middle says what is left.
  - The first lesson says "First lesson of…" and the last says "Last lesson of…", even in a short package where other lines would also fit.
  - "A good time to offer Marcus the next package", with the button "Send a package link", shows when 2 hours or less are left after the lesson, the last lesson included. It is left out when the student already has another package with credit to book. The button opens "Send a package" with that student chosen. It is on Home and Schedule; a request on Requests shows the line without the button.
  - "S$92.15 to your wallet" is what the lesson will add when it ends. The last lesson's amount includes the cents the rounding left, so the amounts on a package's cards add up to the whole package.
  - "Finishing this package unlocks Paid upfront" shows on the lesson that finishes a package, for a coach who can't offer "Paid upfront" yet.
  - A lesson that finishes one package and starts the next shows the one it finishes. A lesson a package pays for in part shows both lines: the package's, and the card's part.
  - A package bought on a test site with payments off shows its bar and line with no wallet amount, because nothing was paid. The sample week's credit was never bought as a package, so its lessons say "Paid with 1 h of credit" and add nothing to "expected from booked lessons" (S$381.40 in the sample week, down from S$762.80).
  - Home's "expected from booked lessons" now counts a booked lesson's credit at what it will add to the wallet: its share of a "Paid per lesson" package, and nothing for credit that was paid upfront or given back, because that money has already arrived or never will.
  - Home's "Your students": a package paid upfront counts for the student it was sent to (for a package sent to a new student, the first student its buyer books for). The line "2 packages about to finish" counts packages with 2 hours or less not yet booked and something still to be taught.
  - Not covered yet: a lesson link the student hasn't confirmed yet shows the card amount until they confirm, even when they have credit, because credit is reserved at confirming; the lesson's own screen and a finished lesson's card don't show the bar.
- A coach giving credit back for a lesson (Recommended details, 9 Dec 2026; the rules are in "Coach-issued credit refunds"). A lesson that was taught now has "Give credit back" on its own screen. Details chosen while building it, for Joshua to change:
  - When. From the lesson's end time until 2 weeks after it. Before the end the coach cancels the lesson or reports weather instead, as before. The rule says "including after the lesson has ended"; this reads it as "once it has ended".
  - How much. Any part of the lesson in 5-minute steps, from 5 minutes up to the whole lesson. The picker opens at the whole lesson and says what the student gets: "Alex gets 30 min of credit back with you." and "Your earnings for this lesson don't change."
  - Changing it. The amount can be changed up or down until the 2 weeks are over, never below credit the student has already booked with. The lesson then says "Given back Sat 12 Dec: Alex gets 30 min of credit.", with "Change". It can't be taken back to nothing.
  - The credit goes to whoever paid for the lesson, with that coach for that sport, and expires like other credit that is given back, counted from the day it was given.
  - Which lessons. Not a free lesson, not one with no one paying, and not one whose card payment failed and is still owed. A lesson that was cancelled with a charge, or that weather stopped, keeps the "Give credit back" it already had, so what is given back never passes the lesson's length.
  - The student is told: a notice is recorded for them, and the credit is in their balance. The student's pages don't show the notice's words yet.
  - On a test site with payments off, a lesson counts as taught once its end time has passed.
- Built so far: saving a card; the wallet with pending and available money, withdrawals and the Wallet tab; the hold on a lesson, and a new one when the lesson outgrows it; the charge at a lesson's end and at a charged cancellation, with the coach's earning; a lesson that is still unpaid; Airwallex's messages to HiCoach; approving a payment with the bank; the coach's lesson screen saying what has happened on the card; chargebacks. The coach's bank account (on the server and its screen in the coach app) and the Payouts page in the admin panel, which sends the Sunday payouts through Airwallex, are built (9 Dec 2026); they have been tried only against a stand-in for Airwallex, not yet in Airwallex's test environment. Not built yet: Apple Pay and Google Pay, which need HiCoach's web address registered with Airwallex and Apple. The lesson link page says when the card is held and that it is charged when the lesson ends.

### Student side, 8 Dec 2026

Joshua's answers of 8 Dec 2026, before slice 7 (student and parent core) was planned. The plan is `docs/superpowers/plans/2026-12-08-slice-7-student-side.md`.

- Web first (Decided): the student's pages are built at hicoach.app first, as Rails pages beside the lesson link, card and chat pages, because students arrive from WhatsApp links with no app installed. The phone app's student screens follow and use the same server rules.
- The order of the pieces (Decided): (1) the student's home and lesson list; (2) cancelling and rescheduling; (3) booking times from the coach's booking page; (4) parents and children; (5) holidays, and picking another time for a skipped week; (6) weather reports, coach no-show and contests; (7) links that open the app.
- The home's address (Decided): `hicoach.app/home`, not `student.hicoach.app/home`. A separate address would make a student who has just confirmed a lesson on hicoach.app sign in again, and would need its own DNS record, hosting entry and Google and Apple sign-in settings. "home" can't be a coach's booking page name.
- What the home shows (Decided), top to bottom: the next lesson ("Tennis lesson with Daniel, Sat 12 Dec, 10:00 am, Bishan"); "Waiting for you" (a lesson link to confirm, a coach's reschedule request to answer); the upcoming lessons of the next 4 weeks; then a card for each coach with Book, Message and the student's credit with that coach ("3 h of tennis credit, expires 1 Oct"). With one coach it reads as "my coach".
- Booking from the coach's booking page (Decided): a "Repeat every week" switch sends a series request, which the coach accepts once as in the coach journeys; picking two slots next to each other makes one 2-hour lesson.
- A child (Decided): a parent adds a child with the child's name and birth year. The birth year lets a coach see the child's age, for example for a kids' class.
- A second parent (Decided): on a child, "Add another parent" makes a link the first parent sends, for example on WhatsApp. The other parent opens it, signs in with Google or Apple, and is linked to the child. The link works once and stops working after 7 days.
- Contesting (Decided): for the 48 hours of the contest window a lesson shows a "Disagree" button; the student types why. It goes in the dispute log, the coach is told, and HiCoach staff decide. Until the admin panel (slice 13) exists, a contest is only recorded.

Details of the first piece, the home (Recommended: Claude's choices, for Joshua to change):

- The home lists the lessons the signed-in login pays for: their own, and their children's (each child's lesson names the child). Group classes they have joined are in the same list.
- A lesson on the home opens its own page, `hicoach.app/home/lessons/<number>`, with the booking details the lesson link page shows once confirmed. Only the login that pays for the lesson can open it.
- A waiting lesson link opens its link page, where it is confirmed. A coach's reschedule request is shown with its new time; the buttons to answer it come with piece 2.
- A request the student sent that the coach hasn't answered is listed under "Waiting for your coach".
- A coach card appears for each coach the login has a lesson, a lesson link or a group class place with. The credit line appears once packages are built (slice 5); "Book" opens the coach's booking page.
- Signed out, the address shows the sign-in buttons. The top of every student page links to the home once someone is signed in.

Cancelling and rescheduling on the student's pages (piece 2; Joshua's answers of 9 Dec 2026):

- Moving a weekly lesson (Decided): a student or parent who asks to move a lesson of a weekly series gets the same three choices as the coach: "This lesson only", "Until a date" (for example Sundays until 31 Jan, then back to Saturdays) and "This and all future lessons". The coach must accept, as for any reschedule.
- Saying why (Decided): when a student cancels, a box "Tell Daniel why (optional)" takes a note of up to 300 characters. The coach sees it with the cancellation. Nobody has to type one.
- Taking a request back (Decided): while the coach hasn't answered a student's reschedule request, the lesson shows "Take back request". The lesson stays at its booked time, the request leaves the coach's Requests list, and the student can then ask for another time or cancel.

Details of cancelling (Recommended: Claude's choices, for Joshua to change):

- A booked lesson that hasn't started shows "Cancel lesson" on its page. For a lesson of a weekly series the student first picks "Just this lesson" or "This and all future lessons"; the second ends the series.
- Before anything is cancelled, a page says what it costs, in the wording of the plan review: "Cancel Sat 19 Dec, 10:00 am? Nothing is charged." or "It's less than 24 hours before the lesson, so you pay S$80 and get no credit." For "this and all future lessons" each lesson is listed with its own line, because one already inside the cancellation window is still charged (see "Series cancellations and holidays").
- The coach is told, with the note. A student who ends a series is told too, as "Recurring lessons" says.
- A cancelled lesson's page says who cancelled it and whether it was charged.
- A request the student sent that the coach hasn't answered (a booking) is taken back with piece 3b: see "Holding the card at booking, and taking a booking back".

Details of answering the coach's request (Recommended: Claude's choices, for Joshua to change):

- A lesson the coach has asked to move shows the request at the top of its page: "Daniel asks to move this lesson", the new time, until when the student can answer and that the lesson stays as booked otherwise, and "Moving a lesson is free." with Accept and Decline.
- When the coach offered several times, each has its own button ("Accept Sun 13 Dec, 9:00 am"); one that has been taken since shows "No longer free".
- A change to the weekly lesson reads "Daniel asks to change the weekly lesson", with the coach app's own sentence for it ("From Sat 12 Dec, every Sun at 9:00 am.") and one line for each week the coach isn't free at the new time: no lesson that week, or the other time the coach picked for it.

Details of asking to move one lesson (Recommended: Claude's choices, for Joshua to change):

- A booked lesson that hasn't started shows "Move lesson" beside "Cancel lesson", unless a request is already waiting on it. For a coach who set "no reschedules" the page says instead: "Daniel doesn't take requests to move a lesson. Message Daniel, or cancel the lesson."
- The move page lists the coach's free times, as long as the lesson, day by day for the next 5 weeks (the same days the coach's own picker shows), leaving out times sooner than the coach's minimum notice. The student ticks one or more, up to the coach's limit, can add a note for the coach of up to 300 characters, and presses "Ask Daniel".
- The coach finds the request on the Requests tab, as before. While it waits, the lesson's page shows the times offered and "Take back request".
- A request that was taken back is not shown to the coach anywhere, and the coach gets no message about it.

Details of asking to move a weekly lesson (Recommended: Claude's choices, for Joshua to change):

- "Move lesson" on a lesson of a weekly series first asks "What do you want to move?": "This lesson only", "Until a date" or "This and all later lessons", each with a line saying what it means. "Until a date" then asks for the last lesson to move, from the series' next 26 weeks.
- A change to the weekly lesson offers one new time (as for the coach), picked from the coach's free times within 6 days of that week's usual day, because a change moves every week by the same amount and by less than a week.
- A later week in which the coach isn't free at the new time doesn't stop the change. The student sees it under the time before sending ("No lesson on Sun 3 Jan: Daniel isn't free then."), and that week has no lesson if the coach accepts. Unlike the coach, the student can't pick another time for such a week; they can ask to move that one lesson afterwards.
- The coach answers it on the Requests tab, where a student's series change was already shown.

Booking from the coach's booking page (piece 3; Joshua's answers of 9 Dec 2026):

- The place (Decided): the student can type where the lesson is ("Where? For example, your condo court") or leave it empty. An empty place shows "To be agreed with Daniel", and the coach fills it in.
- How far ahead (Decided): the booking page offers times up to 4 weeks ahead, the same month students see elsewhere. A weekly lesson runs on after that.
- Several times with "Repeat every week" (Decided): each time picked becomes its own weekly request (every Tuesday 6 pm and every Thursday 6 pm), and the coach accepts or declines each on its own.
- Who sees the times (Decided): anyone with the link sees the coach's free times, never who the other students are. Signing in is needed only to send a request.

Details of the booking page (Recommended: Claude's choices, for Joshua to change):

- The page lists the coach's free 1-hour times day by day, starting on the hour inside the coach's weekly hours, leaving out times sooner than the coach's minimum notice. It also shows the coach's sport and hourly rate, and the cancellation rule in the wording of the plan review, with "After that you pay for the lesson in full" in place of an amount, because a 2-hour lesson costs twice the hourly rate.
- Times next to each other make one longer lesson, up to 3 hours (the longest a lesson link allows). One request can ask for up to 12 times.
- A coach with more than one sport: the student picks the sport, and the lesson takes that sport's rate. A coach with no rate or no weekly hours yet isn't taking bookings on the page; it says so and offers "Message Daniel".
- The form also has: "Repeat every week"; who the lesson is for, when the login already pays for a child's lessons (adding a child comes with piece 4); who books the court (the student, the coach, or not sure yet); and a note for the coach of up to 300 characters.
- Under the form: "Your lesson is booked once Daniel accepts. If someone else is booked for a time first, we'll tell you and you can pick another time."
- While payments are on, a saved card is needed before a request can be sent ("Add a card to book"), and someone with a lesson that is still unpaid can't book until it is paid. Holding the card at booking and taking a booking back are in the next block (piece 3b).
- One booking opens its own page, which says the coach hasn't confirmed yet; several go to the home, under "Waiting for your coach". The coach finds each on the Requests tab, as before.
- A weekly request has no lesson until the coach accepts, so on the home it is one line under "Waiting for your coach" ("Wednesdays at 7:00 am, from Wed 16 Dec") that opens the request's own page. The same time can't be asked for twice by the same person while the first request waits.
- Not yet, when this was written: travel time between lessons (came on 11 Dec 2026: see "Smart scheduling with travel time") and distance surcharges (not built on the coach's side either), (the student's own Google Calendar came on 10 Dec 2026: see "The student's Google Calendar").

Holding the card at booking, and taking a booking back (piece 3b, 9 Dec 2026). The rules were already decided: "a lesson booked closer than that is held at booking" (Charging and credits, 4), a hold is released when a request is declined or lapses (Unanswered and short-notice bookings), and a request the student sent can be taken back (piece 2, 9 Dec 2026). The details are Recommended: Claude's choices, for Joshua to change.

- The hold: while payments are on, each lesson asked for on the booking page that starts within 6 days has its price held on the saved card at the moment the student asks, before the coach is told. A lesson further away is held 6 days before it, as any lesson is. The hold stays while the request waits, and is let go within 5 minutes when the coach declines, accepts someone else for that time, doesn't answer in time, or the student takes the request back.
- A declined card books nothing, as on a lesson link: "Your card was declined, so nothing is booked. Change your card, then book again." When several lessons were asked for at once, none of them is sent, and a hold already placed for one of them is let go.
- A bank that wants to approve the hold with the student (3-D Secure): the request is still sent to the coach, and the student is taken straight to "Approve your payment" for that lesson. Until they approve, the lesson's page says "Your bank wants to approve the payment for this lesson. Approve it now, so the lesson can go ahead when Daniel accepts." If the coach accepts first, the rule for any booked lesson applies: no hold by the deadline (24 hours before the lesson, or already passed for a lesson nearer than that) cancels it as a failed hold, and both are told.
- If the card can't be checked just then (Airwallex doesn't answer), nothing is booked: "Your card couldn't be checked right now. Try again in a minute."
- A weekly request has no lesson until the coach accepts, so nothing is held when it is asked for; its first lessons are held within 5 minutes of the coach accepting, and a hold that fails then cancels that lesson by the usual rule.
- The booking page says so under the form: "For a lesson in the next 6 days, the price is held on your card when you ask, not taken. It is let go if the lesson isn't booked." A waiting booking's page says "S$80 is held on your card, not taken. It is let go if the lesson isn't booked."
- Taking a booking back: while the coach hasn't answered, the booking's page shows "Take back request". It is always free, however close the lesson is, because nothing was booked: the request leaves the coach's Requests list, any hold is let go, and the student can ask for that time again. The lesson is recorded as cancelled with its own reason (the request was taken back), never as a late cancellation. The coach isn't sent a notification, as when a request to move a lesson is taken back.
- A weekly request has a page of its own (hicoach.app/home/requests/...): what was asked for, and "Take back request", which takes back the whole weekly request.

Parents and children (piece 4; Joshua's answers of 9 Dec 2026). The examples: Lisa is a parent, Chloe her daughter, Tom her husband, Daniel their coach.

- What a second parent sees and can do (Decided): once Tom is linked to Chloe with "Add another parent", he sees all of Chloe's lessons on his home, including the ones Lisa booked, and can cancel or move any of them. The parent who booked a lesson still pays for it: a late cancellation Tom makes on a lesson Lisa booked is charged to Lisa's card. Lessons Tom books are his: his card and credits pay.
- How the coach sees a child's age (Decided): the app has a birth year, not a birthday, so it says the age the child reaches this year: "Chloe, 9 this year" for a child born in 2017, seen in 2026.
- The birth year is asked wherever a new child is added (Decided): on a lesson link for a child, when joining a group class for a child, on the booking page and on "Your children". It is required for a new child.
- Removing a parent (Decided, 9 Dec 2026): the parent who sent the link can remove the parent who joined through it, so Lisa can remove Tom, for example when the link went to the wrong person. Each parent can remove only themself otherwise: Tom can't remove Lisa.
- How many parents (Decided, 9 Dec 2026): a child can have up to 4 parents, each added with their own link.
- Fixing a child (Decided): a parent can change a child's name and birth year at any time. A child who has never had a lesson or class booked can be removed. A child with lessons can't be removed, so the coach's records stay whole.

Details of parents and children (Recommended: Claude's choices, for Joshua to change):

- Piece 4 is four small pieces: 4a, children and the birth year on the student's pages; 4b, the coach's app shows the age; 4c, the "Add another parent" link; 4d, what the second parent sees and can do with the child's lessons.
- "Add another parent" (piece 4c) is a button under each child on "Your children". It makes a link, hicoach.app/parent/ and a code, that works once and for 7 days; the page shows it with "Send on WhatsApp", and gives the same link until it is used or ends. Its page says who asks and for which child ("Lisa Moh asks you to join as a parent of Chloe on HiCoach."); the person signs in and presses "Join as Chloe's parent". Chloe is then on their "Your children", and they can book for her. Lisa is told that Tom joined, and Tom is told if Lisa removes him.
- A link that has been used, has ended, is opened by the parent who sent it, or is for a child who already has 4 parents says why it can't be used.
- "Your children" says who else is a parent ("Parents: you and Tom Lee.") and offers "Remove Tom Lee as a parent" to the parent who added him. A parent takes a child off their own list with "Remove": with another parent linked, the child stays the other parent's. A parent who pays for a lesson or class of the child's can't take the child off their list. Lessons a removed parent booked stay theirs.
- "Your children" is at hicoach.app/account/children, with a link from the home. Each child shows the name and "9 this year", with Edit, and Remove when the child has never had a lesson or class booked. "Add a child" asks for the name and the birth year.
- The birth year is picked from a list: this year back to 17 years ago, since a child is under 18. A child's name can be up to 80 characters, as on a lesson link.
- The same name can't be added twice by one parent: "You already have a child called Chloe."
- Children added before the birth year existed keep working. "Your children" shows "Birth year not given yet" and the parent can add it; the coach sees no age until then. When a parent joins a group class and types the name of a child they already have, no birth year is needed; if they give one and the child has none, it is kept.
- The booking page always asks "Who is it for?": "Me", each child, and "A new child" with a name and a birth year.
- Where the coach sees the age (piece 4b): on a request ("Chloe, 9 this year" as its heading), on a lesson's own screen (under the student's name), in New lesson's student picker ("Parent of Chloe · 9 this year") and in a group class's list of students. The small lesson cards on Home and Schedule keep to the name, so they stay short. A child with no birth year shows no age.
- "Removed" means: the child is deleted when no one else is a parent of the child; with a second parent, only the link to the parent who removes them goes.
- What the second parent sees (piece 4d): Tom's home lists Chloe's lessons, weekly lessons, requests and group classes exactly as Lisa's does, whoever booked them. On a lesson Lisa booked, Tom's page adds "Paid by Lisa Moh". Lisa's credits and card stay hers: Tom doesn't see her credit balance, and his own credits and card are never used for a lesson she booked.
- What the second parent can do (piece 4d): cancel a lesson, ask to move it, answer the coach's request to move it, take back a request to move it or a booking the coach hasn't answered (whichever parent made it), and give up Chloe's place in a group class. When cancelling costs something, Tom's page says who it costs: "Lisa pays S$80 and gets no credit", or "Lisa's 1 h of credit for the lesson is used and doesn't come back".
- The parent who pays is told each time the other parent changes their lesson: cancelled it, asked to move it, accepted or declined the coach's request, or took a request back. When the coach answers a request the other parent made, both parents are told. Each page says who did it: "Tom asked to move this lesson", "Tom cancelled this lesson on Sat 12 Dec". Lisa isn't told about her own changes, and Tom isn't told when Lisa changes a lesson she pays for.
- What stays with the parent who pays: approving a payment with the bank, confirming a lesson link the coach sent them, their card and their credits. Only they see the bank's warning on the lesson's page.
- A parent who is removed, or who takes the child off their list, stops seeing the lessons the other parent booked. Lessons they booked themselves stay theirs.

Student holidays and skipped weeks (Joshua's answers of 9 Dec 2026, before piece 5 was built; the rules themselves are in "Recurring lessons": "Holiday periods" and "A skipped week"):

- Group classes in a holiday (Decided): the holiday gives up the student's place in each group class inside its dates, so another student can take it. A member of a weekly class keeps their place in the weeks after the holiday. The coach is told once, with the lessons.
- Removing or shortening a holiday (Decided): each weekly lesson the holiday cancelled that starts more than 24 hours later comes back at its usual time, if the coach hasn't given that time to someone else meanwhile. The coach is told. This is the rule for a coach removing their own holiday. One-off lessons stay cancelled; the student books again.
- Picking another time for a skipped week (Decided): the coach accepts first. The student offers one or more times, the coach accepts one or declines, and the lesson is booked when the coach accepts, as when a student asks to move a lesson.
- Which times can be picked (Decided): any of the coach's free times in the next 4 weeks, the list a student sees when moving a lesson. The nearest free times on the same day, and the same time on other days, come first.

Details of student holidays (Recommended: Claude's choices, for Joshua to change):

- Piece 5 is five small pieces: 5a, the student sets a holiday; 5b, removing or changing one; 5c, picking another time for a skipped week; 5d, the rules for a holiday a coach sets for one student, with the coach's API and the student's Change and Remove; 5e, its screens in the coach's app.
- "Holidays" is at hicoach.app/account/holidays, with a link from the home. It lists the holidays that haven't ended, and "Add a holiday" asks for the first and last day away. A parent with lessons of their own also ticks who is away ("Me", "Chloe"), with everyone ticked to start. Either parent of a child can set the child's holiday.
- Before anything is set, a review page says what the holiday changes: each lesson cancelled with what it costs, in the cancel page's wording ("Cancelled. Nothing is charged.", or "Cancelled. It's less than 24 hours before the lesson, so your 1 h of credit for the lesson is used and doesn't come back."); each week with no lesson made yet ("No lesson that week."); each class place given up; each booking taken back; and when the weekly lesson starts again ("Chloe's weekly lesson with Daniel starts again on Sat 16 Jan."). A holiday longer than a month shows the coach's warning, in case the dates were a slip.
- A holiday can start today, and has no maximum length. A lesson that has started is left alone. Two holidays of the same person can't share a day: "Chloe already has a holiday in those dates."
- A booking in the dates that the coach hasn't answered is taken back, free. A lesson link the coach sent and nobody confirmed is left: the student simply doesn't confirm it. A weekly request that still waits for the coach is left too: when the coach accepts it, its weeks in the holiday are skipped.
- A request to move a lesson into the holiday's dates is left alone; the student takes theirs back, or declines the coach's.
- Each coach the holiday changes something with is told once, with the lessons cancelled (and whether each is charged), the weeks skipped and the class places given up. When one parent sets a holiday that cancels a lesson the other parent pays for, that parent is told the same way. The student gets no "week skipped" notice for a week their own holiday skips.
- A lesson a holiday cancelled says so on its page: "This lesson was cancelled for Chloe's holiday, Sat 19 Dec – Sat 9 Jan. Nothing is charged."

Details of removing or changing a student holiday (Recommended: Claude's choices, for Joshua to change; built in piece 5b):

- Each holiday the student set has "Change dates" and "Remove holiday" on the Holidays page. Either parent of a child can change or remove the child's holiday. So can they a holiday a coach set for the student (Joshua, 9 Dec 2026; see "A coach's holiday for one student").
- A page asks first, as when the holiday was set: each weekly lesson that comes back ("Back on."), each lesson that stays cancelled with the reason, and, for days the new dates add, each lesson cancelled with what it costs.
- A weekly lesson stays cancelled when it is less than 24 hours away, when it was a late cancellation (it was charged, and stays charged), when the coach has given the time to someone else ("Daniel has given this time to someone else.") or is away then, when the weekly lesson has ended, or when another holiday covers it. A week no lesson was made for yet simply goes back to the weekly lesson, and its lesson is made as usual.
- Group classes follow the same idea. A member of a weekly class gets their place back in each week's class in the days removed, when that class is more than 24 hours away and not full. A place in a one-off class stays given up, like a one-off lesson: the student joins the class again from its page.
- Bookings the holiday took back stay taken back; the student asks again.
- Changing the dates removes the days the new dates leave out and sets a holiday on the days they add, each by its own rules. So a later last day cancels the lessons in the added days as setting a holiday does.
- A holiday that has started keeps its first day, and removing it ends it yesterday: the days already past stay as holiday. A holiday that has ended can't be changed.
- Each coach something changes with is told once, with the dates back on and anything newly cancelled. When one parent changes a holiday, the parent who pays is told the same way.

Picking another time for a skipped week (Joshua's answers of 9 Dec 2026, before piece 5c was built):

- Which weeks (Decided): every skipped week of a weekly lesson that is still running, whatever skipped it: the coach's holiday, the coach skipping the week, the time being taken, or the student's own holiday.
- Until when (Decided): until 4 weeks after the skipped week. For example, Daniel's holiday skips Chloe's Sat 26 Dec lesson: Lisa can pick another time until Sat 23 Jan. After that she books a lesson as usual.
- A coach who takes no requests to move a lesson (Decided): still gets these requests, and accepts or declines them.

Details of picking another time for a skipped week (Recommended: Claude's choices, for Joshua to change; built in piece 5c):

- The home lists each such week under "Skipped weeks": "Sat 26 Dec, 11:00 am", "Weekly lesson with Daniel, for Chloe", "No lesson: Daniel is away. Pick another time by Sat 23 Jan." It opens the week's page, hicoach.app/home/weeks/<number>.
- The page says why the week has no lesson and what the lesson costs (the weekly lesson's price), then shows suggestions first (the nearest free times on the skipped day, then the same time on other days), then all the coach's free times as long as the weekly lesson, day by day for the next 4 weeks, not sooner than the coach's minimum notice. The student ticks one or more, up to the coach's limit for a request to move a lesson (with no limit, or "no reschedules", up to 12), can add a note of up to 300 characters, and presses "Ask Daniel".
- It is a booking that waits for the coach, at the weekly lesson's price, place and settings, and is paid as a booking from the coach's page is (held on the card when it is within 6 days). Until the coach answers it is under "Waiting for your coach" ("Instead of Sat 26 Dec. Daniel hasn't confirmed yet.") and can be taken back.
- The coach finds it on the Requests tab as a booking, with "Instead of Chloe's Sat 26 Dec lesson, which was skipped." When several times were offered the coach picks one, as for a request to move a lesson; a time taken since shows "No longer free". The request goes when none of its times can be picked any more, or when the last one's answer deadline passes.
- Once accepted it is a lesson of its own, not a week of the weekly lesson: moving or cancelling the weekly lesson doesn't change it, and it is moved or cancelled as any lesson is.
- One request at a time for a week. While one waits, or once one is booked, the week leaves "Skipped weeks".
- A week with another time picked (waiting or booked) stays skipped if the holiday that skipped it is removed, the coach's or the student's.

A coach's holiday for one student (Joshua's answers of 9 Dec 2026, before piece 5d was built). For example, Lisa messages Daniel that her daughter Chloe is away 19 Dec – 9 Jan:

- Where (Decided): both ways in the coach's app. "Set a holiday" on Schedule first asks who is away, the coach or one student (found by name), and one of Chloe's upcoming lessons has a button for it. Then the dates, the review and the done screens, as for the coach's own holiday.
- Changing and removing (Decided): the coach, the student, and either parent of a child can change its dates or remove it, by the same rules as a student's own holiday (weekly lessons more than 24 hours away come back if the time is still free).
- Who is told (Decided): both parents of a child (Lisa and Tom), or the student when they have their own login, with the dates and each lesson cancelled and what it costs.
- Late charges (Decided): the review has a "Waive the late charges" switch. Turned on, each lesson inside the coach's cancellation window is waived as the Waive button does: Lisa is still charged and gets the whole lesson back as credit with Daniel.

Details of a coach's holiday for one student (Recommended: Claude's choices, for Joshua to change; built in piece 5d):

- It covers only the student's lessons, weekly lessons and class places with that coach, by the student holiday rules: lessons before the window closes are cancelled free, lessons inside it are charged unless the switch is on, and the coach gets no penalty point.
- A booking of Chloe's that waits for Daniel in the dates is left for Daniel to answer.
- It can't share a day with another holiday that already covers Chloe's lessons with Daniel, her own or one Daniel set: "Chloe already has a holiday in those dates." Lisa can still set Chloe's own holiday over those dates, because hers covers every coach.
- The switch shows only when a lesson would be charged. The parents' notification says which lessons were waived; there is no separate "waived" notification.
- When Lisa or Tom changes or removes it, Daniel is told, as for any student holiday, even when nothing comes back. When Daniel changes or removes it, Lisa and Tom are told.
- On Lisa's Holidays page it says "Set by Daniel, for lessons with Daniel only." and has "Change dates" and "Remove holiday".
- In the coach's app (piece 5e), "Set a holiday" opens "Who is away?": "Me" (the coach's own holiday), then the coach's students to search by name. Below them, "Holidays you set for students" lists the ones that haven't ended; tapping one offers "Change dates" and "Remove holiday". A lesson's "Holiday" button opens the dates for that lesson's student. The review shows each lesson in the API's words, a late one in the warning colour, and the switch.

Weather reports, coach no-show and contests (Joshua's answers of 10 Dec 2026, before piece 6 was built). For example, Lisa pays for Chloe's lesson with Daniel, Sat 10:00 to 11:00:

- A report before the lesson starts (Decided): from 8:30 until 10:00, Lisa's weather report asks for a weather cancellation. If Daniel agrees, the lesson is cancelled for weather and the whole hour comes back as credit. A report after 10:00 says when weather stopped play, and only the time not played comes back.
- No answer (Decided): Daniel can agree or say no until 1 hour after the lesson's end (12:00). If he hasn't answered by then, Lisa's report is accepted.
- Coach no-show (Decided): Lisa can tap "My coach didn't show up" from 10 minutes into the lesson (10:10) until it ends. Daniel can answer until the end of that day (midnight). If he hasn't answered by then, it is settled in Lisa's favour: the lesson is cancelled as a coach no-show and she isn't charged. This replaces "if the coach does not confirm, the student can contest it" (see Coach no-show). The end of the day replaces the lesson's end, decided earlier the same day, because a report made at 10:59 left Daniel 1 minute.
- Taking a no-show report back (Decided): while Daniel hasn't answered, Lisa can tap "Daniel is here now", for example when he arrives at 10:12. Her report is gone and the lesson is charged as normal at its end.
- The coach's Disagree (Decided): Daniel also gets a Disagree button on a lesson in the coach app for 48 hours after it ends, for example when Lisa's report was accepted because he didn't answer. It goes in the same dispute log as the students'.

Details of weather reports, no-shows and contests (Recommended: Claude's choices, for Joshua to change):

- Piece 6 is five small pieces: 6a, the student reports weather on the lesson's page, the coach agrees or says no through the coach's API, and an unanswered report is accepted an hour after the lesson; 6b, the student's report in the coach's app, with the alarm-style pop-up and Agree and Say no; 6c, "My coach didn't show up" and the coach's answer; 6d, Disagree for the student and the coach, and the dispute log; 6e, past lessons on the home.
- Who can report: whoever can change the lesson (the parent who pays, the other parent of a child, or a student with their own login). One report per lesson. While it waits, the coach answers it rather than making a report of their own.
- During the lesson the student picks when weather stopped play, every 5 minutes from the start until now, and the lesson's step rounds the time played, as for the coach's report.
- A report before the start that is accepted after the lesson has started counts as weather stopping play at the start: the whole lesson comes back as credit, as a weather cancellation would give.
- Saying no: nothing changes. The lesson is charged in full at its end, the student is told, and can use Disagree.
- Who is told: the coach when the report is made (with the alarm-style pop-up); the student, or both parents of a child, when the coach agrees, says no, or the hour passes.
- In the coach's app (piece 6b), a waiting report is a card in the alarm-style pop-up, on the Requests tab and on Home, above the other requests, and counts in their number. It says what was reported, what agreeing gives the student, and until when the coach can answer, with "Say no" and "Agree". The lesson's own screen has the same two buttons. Snoozing the pop-up hides it for 30 minutes, as for a booking. A report on a lesson cancelled another way leaves the list.
- Coach no-show (piece 6c). Until it is settled the lesson isn't charged, even after its end. A lesson that ends within an hour of midnight, or after it, still leaves the coach an hour after its end to answer.
- The student sees "My coach didn't show up" on the lesson's page, which says what happens before they report it. After the lesson's end, the button that takes the report back reads "Daniel did come". They can report again after taking one back.
- The coach answers "I was there" or "Agree", in the same places as a weather report, in a card of the same kind. Neither answer stands out on the lesson's screen, because agreeing costs the coach the lesson's pay. If the coach was there, the lesson is charged in full and the student can use Disagree.
- A no-show and weather don't mix: a no-show can't be reported while a weather report waits or once weather stopped the lesson (the weather rules give the credit), but it can after the coach said no to the weather. While a no-show waits, no one reports weather, and the coach can't give credit back for the lesson.
- Who is told of a no-show: the coach when it is reported or taken back; the student, or both parents of a child, when the coach answers; everyone, the coach too, when the day ends with no answer.

## Data migration

The live data must move from AWS to Google Cloud without losing it, including students' recurring lessons (Decided). v2 stores data in a new structure (see the data model), so v1's database is not copied across as it is. A one-time import script reads v1's data and writes it into v2's records; it can be rehearsed on a copy of the live database as often as needed before cutover (Decided, 5 Dec 2026). The payment records are handled separately, as below.

What the current database holds (from the code's schema):

| Data | Tables | Moves as-is? |
| --- | --- | --- |
| Accounts and login | users, students, coaches, roles, allowlisted\_jwts | Yes. Password hashes and Apple/Google sign-in IDs sit in the users table |
| Coach availability | schedules, weekly\_availabilities, daily\_availabilities, specific\_date\_availabilities, lesson\_sessions | Yes |
| Bookings | bookings, booking\_items, cancellation\_requests, cancellation\_reasons | Yes |
| Recurring lessons | recurring\_lessons, recurring\_lesson\_items | Yes. Must carry over (Decided) |
| Packages and credits | lesson\_packages, wallets | Yes. Credit balances and expiry dates per student per coach |
| Payments | payment\_transactions, payment\_methods, stripe\_credentials | History moves. Stripe card IDs and coach connected accounts do not work with Airwallex |
| Coach standing | demerits, reviews, achievements, experiences, categories | Yes |
| Social and support | favorites, conversations, messages, notifications, disputes | Yes |
| Marketing | promotions, promotion\_usages, promotion\_banners | Yes |
| Files | Profile photos, package images, chat media on S3 | Copy to Google Cloud storage |
| Settings | platform\_settings (fee, payout schedule, terms, privacy policy) | Yes; fee value changes to 3.4% + $1 |

What carries over:

- Decided: every coach listing; recurring lessons with their time, location and who books the court; and student–coach chat history, which the admin panel shows.
- Also carried over (Decided), so nothing users rely on is lost: user accounts and logins, coach availability, upcoming bookings, packages and credit balances with their expiry dates, reviews, favourites, penalty points, promotions, files such as photos and chat media, and payment history for records.
- Existing email-and-password logins keep working. The backend stays on Rails with the same login library (Devise), and the users table already stores the password hashes.
- Who booked the court (Decided): the current database has no such field, so existing lessons are set to "student booked" automatically, and coaches can change it themselves.
- Saved cards (Decided; migration confirmed by Airwallex on 30 Nov 2026): Stripe transfers saved cards to another processor that meets the top card-security standard (PCI DSS Level 1), as an encrypted file ([Stripe](https://docs.stripe.com/get-started/data-migrations/pan-export)). Airwallex imports such files at no charge ([Airwallex](https://airwallex.com/docs/payments__card-data-migration)). Students then don't need to add their card again, and imported cards count as already saved, so no 3-D Secure step at import (the bank may still ask later). Exceptions: cards saved through Stripe's Link wallet are not exported, and some cards may fail Airwallex's check after import; those students add their card again. Airwallex confirmed on 30 Nov 2026: Stripe prepares an encrypted export using Airwallex's PGP public key, with each card's customer and card details, whether it is for customer-initiated or merchant-initiated use, and where available the original transaction reference and the reason for the merchant-initiated charge. Airwallex processes requests in weekly batches, and migration is typically completed on the day processing begins. Stripe-hosted files generally expire after 30 days, so keep about 10 working days of validity when submitting. Cards migrated as merchant-initiated, unscheduled can be charged after lessons; ask Stripe to include the original transaction reference. After migration, the app must store the Airwallex customer and payment-consent IDs returned for each card. Individual cards can still fail, for example if expired, and 3-D Secure may be requested later where risk or regulation requires it.
- Does not carry over: coach payout accounts (coaches add their bank account in v2; see Payouts and earnings) and push-notification tokens (registered again when users open v2). Stripe's export leaves out payment history, which stays readable in the Stripe dashboard as long as the account is not closed.
- Store listings (Decided): v2 keeps the same App Store and Google Play listings (bundle ID com.app.hiCoach), so it arrives as an update. Users keep the app installed, and the store ratings and reviews stay.

### Cutover plan (Decided)

Cutover is the moment users switch from the old system on AWS to v2 on Google Cloud. It runs in four stages.

1. Weeks before:
   - Build and test v2 against a copy of the live database on Google Cloud, through TestFlight and Google Play internal testing.
   - Tell coaches they will add their bank account in v2 before their first withdrawal (Recommended), so payouts don't stop.
   - Rehearse the whole move once on a copy and time each step.
   - Submit v2 to both stores early and hold its release until cutover day.
   - Ask Stripe to export saved cards to Airwallex and complete the import. Tell only the students whose cards didn't transfer to add their card again in v2.
2. Money switch: lessons that end before cutover are charged and paid out through Stripe; every charge after it goes through Airwallex.
3. Cutover night, announced a week ahead, in a quiet window such as 1am to 5am Singapore time:
   - Put the old app into maintenance mode, so no new bookings are made.
   - Copy the database to Cloud SQL one last time, and the files from S3 to Cloud Storage.
   - Point the app's server address at Google Cloud.
   - Go or no-go check (Decided, 7 Dec 2026): before v2 is released in the stores, a written checklist is run on v2 with the moved data. If any check fails, v2 is not released: the old app comes out of maintenance mode, nobody has lost anything, and the cutover is tried again another night. The checklist (Recommended; to be settled in the cutover's plan): an existing email login and a Google login both work; a coach's schedule for the next 4 weeks matches v1; a sample of students' credit balances and expiry dates match v1; a test card is held and charged through Airwallex; a test payout goes through; a push notification arrives.
   - Release v2 in both stores. This is the point of no return.
   - Switch on the old app's "Update required" screen. The current Flutter app already checks a force-update version in Firebase Remote Config, so raising that value sends every old-app user to update.
4. After:
   - There is no going back to v1 after release (Decided, 7 Dec 2026): new bookings and Airwallex payments exist only in v2, so going back would lose them. Problems are fixed in v2, quickly; the AWS copy is there to look things up.
   - Watch errors, bookings and payments closely for the first week.
   - Keep the AWS copy, read-only, with its backups for 30 days, then shut AWS down.
   - Keep the Stripe account open until the dispute period on its last charges has passed.
   - Change all passwords and keys, including any in the "\[HiCoach\] Account & Key.pdf" file in the backend repo, which was not opened.

Cards that don't transfer (Decided): a recurring student whose card didn't transfer has no card when their first Airwallex hold is due, and the rules would cancel the lesson. For 2 weeks after cutover:

- The lesson is not cancelled when the hold can't be placed.
- The student gets a push notification and email at once, then daily: "Add your card to keep your lesson on \[date\]".
- The coach sees a "card missing" flag on that lesson, so they can remind the student.
- If the card is added at least 24 hours before the lesson starts, the hold and charge run as normal. As soon as a card is added, the add-card reminders stop and the coach's "card missing" flag is cleared (Decided).
- If the card is still missing 24 hours before the lesson starts, the lesson is cancelled.
- After the 2 weeks, the normal rule applies: a failed hold cancels the lesson.

### Building the apps from Windows (Decided: Codemagic's individual plan)

- Build the Flutter app with Codemagic, which compiles the iOS app on its own Mac machines (macOS M2) in the cloud, so no Mac is needed. The current mobile repo already has Codemagic pipelines (codemagic.yaml) that build iOS and Android and ship them to TestFlight and Google Play internal testing.
- Cost: Codemagic's individual plan is a single-user plan with unlimited applications, 500 free macOS M2 build minutes a month (refilled monthly) and 1 build at a time (Codemagic plan page, 1 Dec 2026). HiCoach will use it (Decided). The current repo's release notes estimate about 15–20 macOS minutes for one iOS-and-Android release build. Apple's developer membership, which HiCoach already has, is needed either way.
- Alternative: build on a Mac with Xcode, which is free. A borrowed MacBook works, but every iOS release then needs access to it.
- While building, test the coach app in a browser on the Windows PC first (Decided, 7 Dec 2026: web first). Once the Android and iOS builds start, test on an Android phone or emulator, and on the iPhone through TestFlight builds from Codemagic before release.
- Use the same Apple developer account and bundle ID (com.app.hiCoach), so v2 ships as an update.
- Android signing key: every Android update must be signed with the app's key, which proves it comes from the same developer. Google Play uses two keys: the app signing key, which Google holds when Play App Signing is on, and the upload key, which HiCoach holds to sign each upload. The current build reads the upload key from a key.properties file that is not in the repo. If Google does not hold the app signing key and that key is lost, the app can no longer be updated on its existing Play listing ([Google Play help](https://support.google.com/googleplay/android-developer/answer/9842756?hl=en)).

Finding the Android key, step by step:

1. Sign in to Google Play Console with the account that owns HiCoach and open the app.
2. Go to Protected with Play > Play Store protection > Manage Play app signing.
3. Check that the page shows Google Play managing the app signing key. Checked on 30 Nov 2026: the page shows "App signing key: In use", so Play App Signing is on and a lost upload key can be replaced.
4. A keystore file (android/app/release-key.jks, alias "upload", created 31 March 2022) is committed in the backend repo. Its password was not found in either repo or in the "\[HiCoach\] Account & Key.pdf" file, so it could not be checked against the fingerprint in Play Console. Decided: request a reset instead. Done on 1 Dec 2026 with a new keystore (hicoach-upload.jks, alias upload) created by Joshua; Play Console shows the new upload key becomes valid on 3 Dec 2026 at 12:49 AM. Until then uploads still use the old key; after that, only the new key works.
5. If no one can find it, request a reset: create a new upload key, export its certificate as a .pem file, then on the same page, under "Upload key certificate", click "Request upload key reset" and upload the file.
6. Keep the keystore and passwords in a password manager with a backup, and add them to Codemagic's code signing settings so cloud builds are signed correctly. At cutover, replace the upload key whatever the check shows: the old keystore file sits in a Git repository, so anyone with repo access holds it. Remove it from the repo, and change the admin panel passwords for staging and production, which sit in plain text in the handover PDF.

## Open decisions

Updated 10 Dec 2026. Each item is Joshua's to decide; the slice that builds it can't be planned until it is.

| # | Item | Where |
| --- | --- | --- |
| 1 | Android: Play App Signing is on (confirmed). Upload key reset requested on 1 Dec 2026, valid from 3 Dec 2026 at 12:49 AM. Still to do: back up the new keystore and password in a password manager, load it into Codemagic's code signing settings, and remove the old keystore from the repo at cutover | Building the apps from Windows |
| 2 | Airwallex's prices: Singapore cards are 3.3% + S$0.50 (Joshua, 10 Dec 2026; was 2.9% + S$0.50). Still to get: the price for PayNow (cards issued outside Singapore aren't taken, decided 9 Dec 2026), and any fee for a released hold, the zero-amount card check, a payout and a chargeback | Decisions from the plan review |
| 3 | Answered 7 Dec 2026: a coach who proposes a reschedule can offer several times too, under the same limit as students (no limit unless the coach sets one) | Decisions from the plan review |
| 4 | What counts as an obligation that stops a coach leaving, besides students' unused credits. Recommended: upcoming confirmed lessons and a wallet balance below zero | Decisions from the plan review |
| 5 | Who covers students when HiCoach removes a coach whose wallet holds less than the unused credits on "Paid upfront" packages | Decisions from the plan review |
| 6 | Answered 8 Dec 2026: a student's message with no reply from the coach after 24 hours puts the chat on the list | Chat, 8 Dec 2026 |
| 7 | Answered 9 Dec 2026: the notification settings screen lets a coach turn the daily briefing off, and nothing waiting on an answer can be turned off. Answered 9 Dec 2026: a student with no app installed gets the urgent reminders by email, each with a button to stop them. Still open: whether an unexpected booking request can ring as an alarm on iPhone | Decisions from the plan review |
| 8 | Group classes: the first design answers are in (8 Dec 2026, under Group classes); still open are the points marked Recommended there and its "Still open, for later pieces" list | Group classes |
| 9 | Slice 2's wording list, and the wording added with the 7 Dec answers, best judged on a phone once staging is up (question 6 is answered: "credits") | Slice 2 handover, sections 6.2 and 11.3 |
| 10 | The look of the Declined status chip | Slice 2 handover, section 6.2 |
| 11 | Answered 7 Dec 2026: the coach web app is at coach.hicoach.app on Firebase Hosting, a test site until cutover | Tech stack |
| 12 | The data retention schedule is a draft for Joshua to confirm with HiCoach's accountant or lawyer | `docs/data-retention.md` |
| 13 | Airwallex to confirm in writing: HiCoach's own merchant account may take payments for lessons given by independent coaches, as their payment facilitator; coach payouts can go through the payout API or as a batch (needed before the first real payout: Joshua chose automatic sending on 9 Dec 2026, with no by-hand stage); and what Airwallex needs from each coach (a bank account only, a registered seller, or a ledger account) | Payouts and earnings; Payments: HiCoach as the coaches' business tool, 8 Dec 2026 |
| 14 | Lawyer, before any real payment is taken (8 Dec 2026: Joshua said to build payments, with HiCoach as the coaches' business tool and payment facilitator, not the seller): whether that needs a licence or an exemption under the Payment Services Act, what the terms must say, whether HiCoach may keep interest on money waiting for payout; accountant on GST. Still for Joshua to say: whether the lawyer has already confirmed this | Payouts and earnings; Payments: HiCoach as the coaches' business tool, 8 Dec 2026 |
| 15 | Answered 8 Dec 2026: the lesson card's forecast and rain check may say "rain"; cancellations and reports keep "weather" | Coach Home, lesson cards and earnings data, 8 Dec 2026 |
| 16 | Answered 8 Dec 2026: OpenWeather's free plan for the chance of rain as a percentage; NEA's free data for the rain check and the forecast in words. Read at build, 9 Dec 2026: both allow commercial use and both require a visible credit in the app ("Weather on the lesson card", "Credits") | Coach Home, lesson cards and earnings data, 8 Dec 2026 |
| 17 | Answered 8 Dec 2026: Home's money card opens "Earnings" and must show clearly that it can be tapped; Home also shows a few figures, students and rankings first | Coach Home, lesson cards and earnings data, 8 Dec 2026 |
| 18 | Answered 8 Dec 2026: only trips to lessons count as distance travelled, not the trip home; a lesson more than 1 hour after the previous one is measured from where the coach's trips start | Coach Home, lesson cards and earnings data, 8 Dec 2026 |
| 19 | Answered 8 Dec 2026: Joshua said to continue the build, so the Recommended details of the 8 Dec feedback stand until he changes one: which lesson a previous note comes from, the lesson card's money wording, the lines on a package lesson, and Home's "Your students" card | Coach Home, lesson cards and earnings data, 8 Dec 2026 |
| 20 | v1's chat photos and videos: v2 chat has none (Chat, 8 Dec 2026), so whether the old ones are carried over, and where they would show. Recommended: the text history is carried over and the photos and videos are not | Data migration |
| 22 | Answered 8 Dec 2026: a card declined after the lesson has happened must never happen (Joshua: "I need that to never happen. The card amount should be held which means that it should not decline"). So no lesson goes ahead without its money held: one still without a hold 24 hours before it starts is cancelled (Charging and credits, 5; details Recommended in Payments, "No lesson without its money held"). Answered again 9 Dec 2026 for the case that it still happens: HiCoach's admin is told, the student can't book again until it is paid, and the coach is paid once the money arrives (details Recommended in Payments, "A lesson that is still unpaid") | Payments: HiCoach as the coaches' business tool, 8 Dec 2026 |
| 21 | Payments: the Recommended details of 8 Dec 2026 stand until Joshua changes one: building before the lawyer answers, a bank account only from each coach until Airwallex says more (9 Dec 2026: Joshua decided it is kept with Airwallex only, and that approving the Sunday list sends the transfers automatically), Sunday payouts sent once the admin panel exists, and how a card is saved (one card per login, replaced but not removed), and how a hold is placed (every 5 minutes, at confirming for a near lesson, 3 failed holds over a whole series end it, a lesson booked before payments were on gets no hold) | Payments: HiCoach as the coaches' business tool, 8 Dec 2026 |
| 23 | Answered 8 Dec 2026: a new lesson place must be picked from Google's suggestions and can't only be typed, with an optional "Court or meeting point" line for what Google can't know | Lesson places from Google Maps, 8 Dec 2026 |
| 24 | Student side: the Recommended details of the home (which lessons it lists, a lesson's own page, what waits, the coach card) stand until Joshua changes one | Student side, 8 Dec 2026 |
| 25 | Student side: the Recommended details of cancelling (the cancel page and its wording, each lesson of an ended series listed with its own charge, who is told) of answering the coach's request (the wording on the lesson's page) of asking to move one lesson (the move page, 5 weeks of free times, no message to the coach when a request is taken back) and of asking to move a weekly lesson (the three choices, weeks left out when the coach isn't free) stand until Joshua changes one | Student side, 8 Dec 2026 |
| 26 | Packages and credits (slice 5). Answered 9 Dec 2026: a package is a number of hours of one sport; the coach picks 5, 10 or 20 hours or types another number from 2 to 100, and the credit can be spent on lessons of any length. The plan's other Recommended answers stand until Joshua changes one: credit that doesn't come from a package lasts 52 weeks, a parent's credit pays for any of their children's lessons and their own, credit is always used before the card, the coach types a package's price, and a change to a package applies to later purchases only. The record of a student's credit was built on 9 Dec 2026 with these, and with the Recommended details listed under "The credit a student has". The packages a coach offers were built the same day, with the Recommended details listed under "The packages a coach offers". Buying a package was built the same day too, with the Recommended details listed under "Buying a package", and the package progress on lesson cards with those listed under "Package progress on the lesson card" | `docs/superpowers/plans/2026-12-09-slice-5-packages-and-credits.md` |
| 27 | Student side: the Recommended details of the booking page (what it lists, up to 3 hours in a row and 12 times a request, the form's fields, a saved card needed while payments are on) stand until Joshua changes one | Student side, 8 Dec 2026 |
| 28 | Student side: the Recommended details of holding the card at booking and taking a booking back (a declined card sends none of the lessons asked for; a bank approval still sends the request; a weekly request is held once the coach accepts; taking back is always free and the coach isn't notified) stand until Joshua changes one | Student side, 8 Dec 2026 |
| 29 | Student side: the Recommended details of parents and children (the "Your children" page and its address, the list of birth years back 17 years, one name once for each parent, children added earlier keep working without a birth year, "A new child" on the booking page) stand until Joshua changes one | Student side, 8 Dec 2026 |
| 30 | Answered 9 Dec 2026: the icon style is Material Symbols Rounded, not Lucide. Joshua compared five styles drawn on the coach Home and lesson screens and picked it: it has all 77 icons the app uses, tennis included, and its names match today's Material icons. The swap is built (9 Dec 2026), with the decorative icons Joshua picked removed and duplicate drawings merged (72 icons now, counting those added since); the line weight 360 stays Recommended until he has looked at the trial build | `docs/brand.md`, "Design rules" and "Shape, spacing, elevation, icons" |
| 31 | What a package earns HiCoach, now that Airwallex takes 3.3% + S$0.50: the fee is taken once on a package, so HiCoach keeps S$1.50 of a S$1,000 package paid by card, against S$6.00 from ten S$100 lessons paid one by one. Recommended: charge the S$1 for each hour of credit in a package. Until decided, the fee on a package stays 3.4% + S$1, taken once | Decisions from the plan review |
