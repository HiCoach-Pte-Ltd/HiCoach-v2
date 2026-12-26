# HiCoach v2 roadmap

What is built, what is left before launch, and what waits on Joshua. Brought up to date on 23 Dec 2026,
and "Where things stand", "Not tried for real yet" and
"Known gaps" on the night of 25 Dec.

Everything older is in `docs/roadmap-history.md`: which piece was built when, every feature by slice, each bug that was
found and fixed, the decisions made for Joshua, and the full account of what was tried and how.

Whoever builds, fixes or decides something changes its line here in the same pull request. Keep a line to one or two
sentences. The rules themselves are in `docs/requirements.md`.

## The launch line

"Cutover" is the night v2 replaces v1: the old app is switched off, the data is moved to Google Cloud, and v2 goes out
as an update on the same App Store and Google Play listings (`docs/deploy/cutover.md`).

Decided 7 Dec 2026: everything in the spec is built before cutover, except what is under "After launch" on this page.

## Where things stand (25 Dec 2026, night)

**In short.** Nearly everything in the spec is built and tested. Every change that Joshua said yes to is in, but two that need something more
of his: P54 (#1550) three details, and Q20 (#1558) his bookkeeper. In the night of 25 Dec he said yes to #1963, #1990, #1995, #1997, #2000, #2006 and #2033,
and all are in. Seven finished changes wait for a yes of his: #2012, #2028, #2044, #2046, #2058, #2059 and #2067. #2057 is built and being repaired. The order is in the newest hand-over, `docs/handover/2026-12-25-build-loop-handover.md`, section 4.

No one uses v2 yet, and no try of the app on a real phone is recorded. What is left is mostly trying it for real, the live server, the move
from the old app, and Joshua's answers.

| Part | State | What is left |
| --- | --- | --- |
| Signing in, Home, Schedule (slices 1 and 2) | Built | A real email through Amazon SES |
| Lesson links and the student's page (slice 3) | Built | Nothing |
| Payments (slice 4) | Built | Apple Pay in the iPhone app. A try of most of Airwallex's steps ("Not tried for real yet") |
| Packages and credit (slice 5) | Built, with PayNow on hicoach.app | Airwallex's yes in writing to packages that renew by themselves (M263, #1997). Making a closed account's kept name and email anonymous after 7 years |
| Coach set-up (slice 6) | Built | Nothing |
| The student and parent app (slice 7) | Built. Hand-over: `docs/handover/2026-12-17-slice-7-handover.md` | A try on a real phone, the card above all |
| Notifications (slice 8) | Built. Hand-over: `docs/handover/2026-12-13-slice-8-handover.md` | A push has never reached a phone |
| Calendars (slice 9) | Built. Hand-over: `docs/handover/2026-12-14-slice-9-handover.md` | Neither calendar has met a real account. Google's approval |
| Chat (slice 10) | Built | Nothing |
| Find a coach, reviews, favourites, promo codes, banners (slice 11) | Built | hicoach.app shows it once Joshua opens it on the night |
| Coach insights (slice 12) | Built | Nothing |
| Admin panel (slice 13) | Built, with "Close HiCoach" (#1148). How staff use it: `docs/staff-handbook.md` | Nothing |
| Group classes (slice 14) | Built, paid class by class, with rain (#1118) and disagreements (#937) | Deleting the old monthly payment code and its tables, when Joshua says |
| The move from v1 (slice 15) | People, credit, lessons, chats and coaches' photos and videos are built. A rehearsal on a real copy on 21 and 22 Dec passed every number (`docs/deploy/cutover.md`) | Moving saved cards from Stripe, the 2-year archive, and a rehearsal of the whole night |
| The live server | Its script is written, and has run only against a stand-in for Google Cloud: `docs/deploy/live.md` | Joshua's answers there, then making it |
| Crash reports | Built, switched off | A sentence in the privacy policy, then `docs/deploy/joshua-steps.md`, section N |

## Decided on 23 Dec 2026

The youngest age (#1707, #964), rain in a class (#1118) and disagreements about a class place (#937) are built. One is left: the list of
offensive words (Q1) is built and off, until Joshua has approved the list. Three changes that wait for him are open pull requests
with the question in their title: P54, Q20, and twelve choices about looks (#1685).

## Next, in order

The whole order, with who does each step and what it needs, is the table at the top of `docs/deploy/joshua-steps.md`. In short:

1. Joshua's emails to other companies, because they take longest: the saved cards wait about 4 weeks (section Q there), and Airwallex's written yes (J).
2. The test build on a real iPhone and Android phone, with the tries below. Joshua's answers: the short list is at the top of `docs/decisions-to-check.md`.
3. The live server, with its jobs off (`docs/deploy/live.md`, steps 1 to 4), once Airwallex has approved the real account.
4. A rehearsal of the night on the empty live server.
5. The jobs on, and one real card and one real payout.
6. The app to both stores, held there (`docs/deploy/joshua-steps.md`, section O), then the night itself (`docs/deploy/cutover.md`).

## Things only Joshua can do

The steps, with every click, are in `docs/deploy/joshua-steps.md`. The letter is the section there. This is a selection, and not in order: the table there has all of them.

| What | Section | Needed for |
| --- | --- | --- |
| Start the move of saved cards from Stripe | Q | Cutover. It waits about 4 weeks on others |
| A test build on his phones, then the tries | A | Everything under "On a real phone" below |
| The Google Calendar key now; Google's approval is asked for right after the night | E | Google Calendar. Until it is approved, at most 100 people can connect |
| App Store Connect's privacy answers, Google Play's full-screen notice form | O (step 4), G | The store releases |
| Five emails to Airwallex: what a card check, a payout, a dispute and a refund cost; the answer of 11 Dec in writing; HICOACH on card statements; hicoach.app registered for Apple Pay and Google Pay | J | Before any real payment |
| Crash reports | N | Knowing when the live app breaks |
| Apple's key for people who close their account | P | The store release |
| Make the code on GitHub private (decided 23 Dec 2026). It costs about US$19 to US$25 in an ordinary month, and needs a way to pay first: Q39 in `docs/decisions-to-check.md` | `docs/deploy/live.md`, step 3 | Before the live server opens |
| Make the live server | `docs/deploy/live.md` | Cutover |
| After cutover: take the rehearsal copy down | I | It costs about US$15 to US$25 a month while it exists |

One pull request waits for him: #670 has the fixes on the live website. He decided on 23 Dec 2026 to publish them, and he merges
it himself.

## Not tried for real yet

Tests cover each of these. Nobody has seen them work outside a test, a stand-in or a browser on the build machine.
What could go wrong with each company's part, and which row of `docs/deploy/joshua-steps.md` it belongs to, is on one page: `docs/deploy/not-seen-yet.md`.

**On a real phone:** the whole app. Above all:

- adding a card, the bank's approval, a card from abroad, and closing the card screen halfway;
- a push with the app open, in the background and closed; the alarm on the lock screen, with sound and on silent;
- Apple Calendar on an iPhone, and coming back to the app after connecting Google Calendar;
- a hicoach.app link that opens the app, and an install from a coach's page;
- the "Update required" screen, the photo and video pickers, no signal, and the screen readers (VoiceOver, TalkBack);
- what came in after build 28: "Buy another?", a parent who takes over a child's sign-in, a phone set to another country's time, and all-day events
  marked Busy in Apple Calendar. The iPhone app hasn't been built since, and Swift code changed twice (#1836, #1537).

The steps are under "The tries on a test build" below.

**With Airwallex's test system** (what to try there, one by one: `docs/deploy/airwallex-tries.md`)**:** saving a card, holding it for a lesson, Apple Pay and Google Pay on the web, and
PayNow, have worked. So did holding S$60 for a class place on a saved Google Pay test card, except that joining for two
people at once was refused twice and worked a few minutes later (below). Not tried: the charge when a lesson ends, a
package bought by card, a second card on a payment whose first card was declined (#1887), a refund and its fee, a payout, a dispute, a new fee, a hold the bank has dropped, and
Airwallex's messages to HiCoach. Whether Airwallex and a bank accept the "Evidence" page as it prints isn't known.

**With other companies:** a real Google Calendar; Google and Apple sign-in for people who moved from v1; an email through
Amazon SES, also to one of Apple's private addresses; staff's Google sign-in to the admin panel.

**On the test site:** Claude walked seven of the eight stories below on 23 Dec 2026 as Daniel and Lisa, at phone and
computer width, as far as they go without staff, a finished lesson or a new card. What was seen is in
`docs/roadmap-history.md`, "The eight stories". Not tried:

- a lesson's end and its charge, a late cancellation, rain, a disagreement, buying a package, the waiting list being
  joined, and a withdrawal;
- a chat message arriving at once on hicoach.app. In the coach app it did, on an open chat, within half a second.
  Claude's network passes no web socket to hicoach.app's test address, so Lisa's page asked every 20 seconds instead;
- why "Your card couldn't be checked right now. Try again in a minute." came twice, about 7:22 and 7:23 pm on 23 Dec,
  when Lisa joined a class for herself and Chloe together. The reason is in the test server's log, on the line that
  starts "PlaceHold: hold for class";
- whether the limit on password tries counts by the person's own address.

**Seen only with a stand-in for Airwallex:** an answer that is lost, and one thing pressed in the app and on hicoach.app at the same moment (paying,
joining, cancelling late, adding a card). Each happened once (25 Dec 2026).

**The move:** v1's saved cards, a real v1 password in v2, the live server's own steps on Google Cloud, and the night from
start to end.

**Whether Apple accepts** "Close your account" as its "delete account".

### The tries on a test build

About 30 minutes with an iPhone and an Android phone, between 8 am and 10 pm: at night a request comes without the alarm, on
purpose. Tick each one, and send Claude the number and what you saw, also when it worked. If you have to stop, stop
anywhere: the most important are first. How to get the app is in `docs/deploy/joshua-steps.md`, section A.

The two people are Daniel, the coach (`daniel@example.sg`), and Lisa, a parent (`lisa.moh@example.sg`). They share one
password. No real money moves. Never type a real card, and don't press Apple Pay or Google Pay: those use your own.

**Daniel is on holiday from Thu 24 to Sun 27 Dec 2026.** So he has no lesson on those days, and the first times Lisa can
book are on Mon 28 Dec. That is right, not a fault.

**First, about 30 minutes**

- [ ] **1. The app opens, and you can sign in** (4 minutes). Open HiCoach on both phones. Press **Sign in with email**. The
  iPhone is Daniel, the Android phone is Lisa. If it asks for a WhatsApp number, type your own and press **Continue**.
  Then, if "Turn on notifications" comes, press **Continue** and **Allow**.
  - After "The try over the old app" both phones are signed in as Daniel, and notices are allowed already. Leave the iPhone as it is.
    On the Android phone sign out (his photo at the top of Home, then the bottom of the page) and sign in as Lisa.
  - You should see: the green HiCoach icon and name, the logo while it starts, then each person's Home with their next lesson.
    The first time can take half a minute, because the test site sleeps when nobody uses it.
  - If it closes by itself, or says there is no connection, stop here and tell Claude.
- [ ] **2. A request reaches a closed iPhone** (5 minutes). On the iPhone, swipe HiCoach away and lock the phone, with
  the sound on. On the Android phone, as Lisa, press **Book** beside Daniel, pick a free time, press **Next**, then
  **Book now**. If it asks whether to repeat every week, press **Just this lesson**.
  - If it asks for a card first, use `4035 5010 0000 0008`, any later date and any 3 digits.
  - You should see: within a minute a notice on the locked iPhone, with a sound. Tap it: the request opens. Press
    **Accept**. Lisa's phone then says that the lesson is confirmed.
- [ ] **3. The alarm on a locked Android phone, on silent** (6 minutes). Sign out on both phones (Daniel: his photo at the
  top of Home, then the bottom of the page. Lisa: **Account**, at the bottom). Sign in the other way round. As Daniel on
  Android, press **Open settings** on "Show requests over the lock screen", if it comes, and allow it. It comes once, so not if you
  allowed it before. Go back to the
  app, swipe it away, lock the phone and put it on silent. As Lisa on the iPhone, book another time, again
  with **Just this lesson**.
  - You should see: the Android screen lights up with the request over the lock screen, and makes no sound.
- [ ] **4. A card, and the bank's page** (6 minutes). As Lisa on the iPhone: **Account → Your card → Use a different card**
  (or **Add a card**).
  - Close the form halfway: nothing is saved, and the old card is still there.
  - Card `4012 0003 0000 0088`, any later date, any 3 digits: the bank's page asks for a code. Type `1234`. You should come
    back to the app by yourself, with the card saved. Nothing is taken.
  - Card `3569 5999 9909 7585`, from Thailand: it is refused, and the card before it stays.
  - Tell Claude what the form shows as the amount, and whether it has a "save this card" box.
- [ ] **5. A hicoach.app link opens the app** (2 minutes). Send yourself `https://hicoach.app/daniel-reyes` in WhatsApp and
  tap it on both phones. Don't type it into the browser: that never opens an app.
  - You should see: as Lisa, Daniel's booking page inside the app. As Daniel, the app opens on his own Home, because the
    page is his. On Android 11 or older the browser opens
    instead, on purpose. A link copied from the test app starts with the test site's own address, so it opens the browser
    too.
- [ ] **6. Sign in with Google and with Apple** (4 minutes). Sign out on both phones. Press **Continue with Google** on
  Android and **Continue with Apple** on the iPhone, with your own accounts.
  - You should see: a new account, which asks for a WhatsApp number and then "How will you use HiCoach?". If you used
    that account on the test site before, or your Google and Apple accounts have the same email, it is the same account
    again and may open on its Home: also right. Any other sentence: send it to Claude.
  - Then sign out on both phones.
- [ ] **7. Apple Calendar, as Daniel on the iPhone** (4 minutes). Sign in as Daniel. His photo at the top of Home →
  **Calendar** → **Use Apple Calendar**. If it asks "Use Apple Calendar instead?", press **Use Apple Calendar** again: he starts
  as connected to a made-up Google Calendar. Then allow full access.
  - You should see: his coming lessons in the iPhone's Calendar app, in a calendar called HiCoach.
  - Then put an event of your own in another calendar there, on Tue 29 Dec from 6 to 7 pm, and open HiCoach again. Wait a
    minute. As Lisa on the Android phone, press **Book** beside Daniel and pick Tue 29 Dec: 6:00 pm is no longer free.
    Another day works too, after his holiday and at an hour he teaches. At any other hour he was never free.

**When you have more time**

- [ ] **8. No signal.** As Daniel, switch on Flight mode and open the app. Home shows the lessons as last loaded, with
  "Last updated" and a time.
- [ ] **9. A photo.** As Daniel: his photo → **Photo and showcase video**. Pick a photo, then a short video.
- [ ] **10. More of the calendar.** As Daniel, after try 7. Move the lesson that Lisa booked (**Reschedule**), and accept the
  new time as Lisa on the other phone: until she does, it stays where it was. No other student in the test can answer.
  Then cancel a lesson. The iPhone's calendar follows while HiCoach is open. Delete a lesson there: it comes back.
  Turn it on as Lisa, then sign out: the HiCoach calendar goes away.
- [ ] **11. Installing from a coach's page, on Android.** Remove the app. Open
  `https://hicoach-backend-staging-139369729295.asia-southeast1.run.app/daniel-reyes` and press its Google Play button.
  Install and open: after signing in as Lisa you see Daniel's page.
- [ ] **12. Google Calendar,** once its key is on the test site (`docs/deploy/joshua-steps.md`, section E).
  Press **Disconnect** first if Daniel is still connected to a made-up account. After try 7 he isn't, and the app asks
  whether to use Google Calendar instead of Apple's: say yes. Then connect your own Google account as
  Daniel in the app: you come back to the app by yourself, also on the iPhone.

- [ ] **13. A holiday that somebody else changed.** Be Daniel on both phones, and keep to this order.
  1. First phone: **Schedule → Set a holiday → Your holidays → Add another holiday**. Pick Tue 19 to Wed 20 Jan, and set it.
  2. First phone: **See your holidays**, then **Remove** under that holiday. Stop at the page with the red **Remove holiday**.
  3. Second phone: **Schedule → Set a holiday → Your holidays**, then **Change dates** under the same holiday. Make it
     Tue 19 to Fri 22 Jan, and save it.
  4. First phone: press **Remove holiday**.
  - You should see: "Nothing was done: you changed this on another phone or computer", with the new dates. Pressed once more, it is
    removed, and that is right. What the phone saw travels in a way some networks drop, so this is worth one try. If the
    holiday goes at the first press, tell Claude.
  - Pressing **Remove** only after the second phone has saved is no test: the first phone then reads the new dates.

"Update required" can't be tried yet: the test site asks nobody to update, and making it ask would lock out both phones.

## Known gaps, left as they are

Each line was held against the code on 24 Dec 2026. Those about credit and class places were looked at again on 25 Dec, and #2033 brings a measured line for Airwallex being down.

- A video filmed on an iPhone may not play in Chrome on Android or Windows. The fix may cost money, so it is Joshua's call.
- "Find a coach" on hicoach.app says the page isn't there until Joshua opens it on the night (`docs/deploy/live.md`, "Step 10").
- A push whose job runs late can tell of something already answered. Jobs normally run within seconds.
- A weekly lesson or class of a switched-off account that can't be closed stays open until a developer mends it. HiCoach tries
  again every minute, and no card is held or charged for it.
- Nothing in the admin panel pays back or ends one student's unused credit. A person gives it up when they close their account (#2000). Money for a class place can't be given
  back there once the 48 hours are over, as a lesson's can.
- Two findings of the student pages' design audit are matters of taste and wait for Joshua: 18 and 21
  (`docs/reviews/2026-12-09-student-pages-design-audit.md`).
- If the server stops just after a refund goes through in its very first answer, or just after staff mark one as settled, what
  the bank's dispute still takes is worked out only at the next message about that dispute (#1864).
- Firebase Analytics isn't built.
- New code can't be put on the rehearsal site from GitHub yet.
- While Airwallex is down, the checks of payouts, refunds and disputes stop at the first one it gives no answer about. Card holds,
  lesson charges and class payments (every 5 minutes) still ask about every one, 20 to 60 seconds each, because a missing answer
  at a deadline decides whether a lesson or a place goes on. One run of each goes at a time, and the next starts beside one that
  lasts longer than 15 minutes, within 30. Measured on the jobs worker on 25 Dec 2026: with 80 lessons to charge and 60 cards to
  hold a code waits 2 seconds, with twice as many up to 2 and a half minutes (`docs/deploy/bad-days.md`). Package renewals and
  purchases (every hour) ask about every one too. Read in the code, not measured: they can't fill the 10 places, as that takes
  hundreds waiting at once.
- The issues still open on GitHub (#247, #249, #252, #255, #260, #263, #265 and the list #266) are fixed or couldn't be
  made to happen again. Look at each once on the test site, then close it. Fixed, as read in the code: #247
  (Withdraw with no bank account opens the Bank account screen), #249 (Home has no Withdraw line with nothing to withdraw), #255 (a
  search result opens the chat), #260 (no button floats over the page), the missing message in #252, and the fee in
  #265 (a S$80 lesson pays S$76.12). The links in #265 still show the test server's own address.

### The eight stories

Each story walks one job across the coach app, hicoach.app and the admin panel, as a test in
`backend/test/integration/stories/`. All eight are built and pass, with no dead end. Seven were walked part of the way
on the test site on 23 Dec 2026, all but 6 (`docs/roadmap-history.md`, "The eight stories").

1. A lesson link, from sending it to the money in the coach's wallet.
2. A booking from the coach's page, accepted, with both told.
3. A late cancellation, a moved lesson, and rain.
4. A package bought and its credit used.
5. A chat, and a lesson made from it.
6. A disagreement that staff decide.
7. A group class with its waiting list.
8. A withdrawal and its payout.

## After launch

- A small suggestion: a setting on GitHub that lets a change in only once its checks are green. The check called "Tests" can't simply be required, because
  a change to the docs alone never starts it. Joshua hasn't been asked yet.
- "Show more" for the classes in Find a coach. Its first page shows every open class. From about 50 open classes it shows the first ones and a "Show more".
- AppsFlyer, for iPhone fresh-install links and install attribution (spec: planned for later).
- Browsers told to run only HiCoach's own page scripts. The staff panel's questions are ready for it. The rule itself waits as the
  draft "After launch: ..." on `claude/script-nonces`, first as a report that blocks nothing. On Claude's machine 1,951 pages
  worked under it. Before it is switched on, the real scripts of Airwallex, Google and Apple have to be tried on the test site,
  and every page added since has to follow it: no script inside a button, a form or a box, and the page's own mark on each `<script>`.
- An order number made from facts, and Airwallex asked for it before a payment is made. The number says what is paid (the lesson, or
  the package that renews) and which try it is. Today it is new each time. Why: when the database has gone back to an earlier time,
  HiCoach would find the payment it forgot, and nobody pays twice (`docs/deploy/bad-days.md` does that by hand). What it could break: a
  changed price under the same number, the same package bought twice on purpose, a real second try after a card said no, and a
  coach's withdrawal that was lost. Only the real Airwallex can show whether its list knows a payment made a moment ago.
- A press that is repeated after a lost answer, while HiCoach is closed. Lisa presses "Book now", the lesson is booked, and the answer never reaches her. HiCoach
  closes, and she presses again. She reads "HiCoach is closed for a short while, so nothing was booked, bought or saved.", although the first press went
  through. The way to mend it: the app and the website send a key of their own with each press, and the same key gets the first
  answer again, also while HiCoach is closed.
- A draft of a report on the server. Android may close HiCoach while somebody picks a photo or PDF for it, and the
  words of the report are then lost. They aren't kept on the phone: a report is about money and may name a child.
- Words to settle after the opening. Each is one thing said in two ways, found when all the texts were read side by side on 25 Dec 2026.
  None is wrong, and none stops anybody. "Move" and "Reschedule" (D100) and the last day of credit (D107) are asked already.
  - "1 credit used, 9 left" on a lesson, "9 h of credit" on packages and when booking. Both are Joshua's decisions.
  - A card hold that ends: "released" for the coach, "let go" for the student.
  - Credit put aside for a lesson: "reserved" for the coach, "kept for your coming lessons" for the student.
  - The bank's step: "Approve the payment", "Approve with your bank", "Approve it with your bank".
  - Dates from one day to another: "Thu 24 – Sun 27 Dec" for a holiday, "21 to 27 Dec" in the coach's calendar.
  - "No-show report" in a notification's title, "didn't show up" in sentences.
  - A coach's tag "Group lessons" (from the old app), "Group classes" everywhere else.
  - "Cancellation window" for the coach, "free to cancel until" for the student.

## Decisions made for Joshua

They are in `docs/decisions-to-check.md`, the money ones first. The longer notes behind the older ones are in
`docs/roadmap-history.md`, under the same heading.

## Questions for Joshua

The short list to answer from is at the top of `docs/decisions-to-check.md`. Here is each open question in full. On
23 Dec 2026 Joshua's earlier messages were read again. A question he had already answered says "Answered" here, and his
words are in `docs/decisions-to-check.md` under "Already answered by Joshua". Don't ask those again.

- From the many agents of 23 Dec 2026. On 24 Dec, and again on 25 Dec for the changes that were ready, Joshua wrote "Put them all in", which answered most of these. Nothing is changed for the others until you answer; each is told in full in
  `docs/decisions-to-check.md` under its number.
  1. Answered. M200 (money): which month a lesson that ends at midnight on the last day counts in. Recommended: the
     month of the
     lesson.
  2. Answered, 24 Dec: as recommended. P4 (privacy): a sentence about crash reports in the privacy policy, before they are switched on.
  3. Answered: yes. P20: may Lisa remove a parent that Tom added, once she has removed Tom? Recommended: yes.
  4. Answered, 24 Dec: as recommended. P21: should the admin panel's searches stay out of the web address? Recommended: yes.
  5. Answered: yes. P22: should only someone who approves payouts be able to switch off another? Recommended: yes.
  6. Answered, 24 Dec: as recommended. P23: may people change their own name? Recommended: yes.
  7. Answered: yes. P24 (legal): the app's terms sentence on hicoach.app's sign-in box too? Recommended: yes.
  8. Answered, 24 Dec: as recommended. P25 (privacy): the court or meeting point in the message a coach shares? Recommended: yes for a lesson link, no for a
     class.
  9. Answered, 24 Dec: as recommended. P28: when HiCoach's staff change a child's lesson, tell the other parent too? Recommended: yes.
  10. Answered, 24 Dec: as recommended. P30 (privacy): hide a child's name and place on a lesson link from someone signed in to another account?
     Recommended: yes.
  11. Answered: all six. D1 to D6: six design changes that are a matter of taste.
  12. P38: somebody reports a chat or a coach: how fast do your staff act? Apple asks for "timely responses".
     Recommended: within 24 hours, if you can keep that every day.
  13. Answered, 24 Dec: as recommended. P39 (legal): two short legal texts: what people may not post, and how long data is kept. Use them? Google and
     Apple ask for them. Recommended: yes.
  14. Answered, 24 Dec: as recommended. P40 (privacy): your staff switched somebody off, or removed a coach. After how long does that count as a closed
     account? Today never. Recommended: after 3 years.
  15. Answered, 24 Dec: as recommended. P1 (privacy): the screen for closing an account doesn't name everything HiCoach keeps. Change its words, and
     delete what nothing needs? Recommended: yes to both.
  16. Answered, 24 Dec: as recommended. P37: everyone is signed out 30 days after signing in, even with daily use. May people stay signed in while they
     use HiCoach, for a year at most? Recommended: yes to both.
  17. Answered, 24 Dec: as recommended. Q23 (legal): the privacy policy must say how long things are kept and how to be deleted, and must name a child's
     birth year: agree to the words? Recommended: yes, with the answers under Q23.
  18. Answered, 24 Dec: as recommended. Q38: a free check on GitHub that the iPhone app still builds, after each change to the app? Recommended: yes.
  19. Answered, 24 Dec: as recommended. Q39: making the code private will cost about US$19 to US$25 a month: switch once the many agents have stopped,
     with a way to pay set up first? Recommended: yes.
  20. Answered, 24 Dec: as recommended. #830: show moved students on their own screens by when a card is needed? Today only an email and a notice say so.
     Recommended: yes.
  21. Answered, 24 Dec: as recommended. M155 (money): Airwallex can't be reached when a lesson's money must be held: cancel the lesson 24 hours before
     it all the same? It matters on the first bad evening. Recommended: no: wait until 12 hours before, then the coach
     decides.
  22. Answered, 24 Dec: as recommended. M163 (money): a lesson was taught though no card could pay for it, because HiCoach's timed work had stopped: is
     it owed? Recommended: yes, and the coach is paid once it is paid.
  23. Answered, 24 Dec: as recommended. M164 (money): the check for too few students never ran, so a class of 1 may have gone ahead or not: do staff ask
     the coach before anybody is charged? Recommended: yes.
  24. Answered, 24 Dec: as recommended. M165 (money): Lisa has removed Tom as Chloe's parent. May she still cancel a lesson that Tom booked, late, so
     that Tom pays S$80? Recommended: yes, as today.
  25. Answered, 24 Dec: as recommended. M166 (money): only S$80 of a S$160 lesson arrives, after the lesson: is the other S$80 owed? Today nobody asks
     for it. Recommended: yes.
  26. P41: is HiCoach registered with Google for Android phones? Without it a phone in Singapore can't install or
     update it, today's app included. Recommended: a look of 2 minutes this week, see P41.
  27. Answered, 24 Dec: as recommended. P42: Google asks for a way to block somebody who writes in public. HiCoach has "Block" only in a chat. Send it
     in like that? Recommended: yes, and build more only if Google asks.
  28. Answered, 24 Dec: as recommended. M168 (money): a coach cuts a package's credit from 52 weeks to 26 at the same price: ask the student before it
     renews? Recommended: yes, as for a higher price.
  29. Answered, 24 Dec: as recommended. M169 (money): may a coach change the price of one booked lesson, for example from S$80 to S$60? Recommended:
     yes, but only to a lower one.
  30. Answered, 24 Dec: as recommended. M170 (money): a student's bank stops HiCoach using their saved card. Today the student hears it only when a
     lesson is cancelled, 24 hours before: tell them at once? Recommended: yes. The most urgent of these.
  31. Answered, 24 Dec: as recommended. M171 (money): staff settle an unpaid lesson: who is told? Recommended: the student, only when it is marked paid.
  32. Answered, 24 Dec: as recommended. M172 (money): it was Sarah's money for Chloe's class, and the class is Lisa's to pay now: may HiCoach hold
     Lisa's card too, while Sarah's money waits with staff? Recommended: yes.
  33. Answered, 24 Dec: as recommended. M173 (money): a cancellation on 31 December is charged just after midnight: in which year does the coach's money
     count? Recommended: the year of the cancelling.
  34. Answered, 24 Dec: as recommended. Q40: a student or coach disagrees about a lesson: email your staff at once, as for a report? Recommended: yes,
     to hello@hicoach.app.
  35. Answered, 24 Dec: as recommended. Q41: photos and PDFs on a disagreement aren't checked for viruses: fine for the launch? Recommended: yes.
  36. Answered, 24 Dec: as recommended. Q42: Apple Pay and Google Pay inside the apps: after the launch, with the forms started now? Recommended: yes.
  37. Answered, 24 Dec: as recommended. Q43: HiCoach doesn't know public holidays, so a weekly class runs on Chinese New Year unless the coach sets a
     holiday: change that? Recommended: not now.
  38. Answered, 24 Dec: as recommended. Q44: GitHub doesn't run the server's tests when only the scripts for the live server change: run them then too?
     Recommended: yes.
  39. Answered, 24 Dec: as recommended. P44: may the coach app say, as the other pages do, that HiCoach too can see a coach's WhatsApp number?
     Recommended: yes.
  40. Answered, 24 Dec: as recommended. P45: somebody gets a second, empty account by accident and types the same WhatsApp number: who is told?
     Recommended: only staff.
  41. Answered, 24 Dec: as recommended. P46: everybody on the staff list can read all reports: keep some people out? Recommended: not while the team is
     small.
  42. Answered, 24 Dec: as recommended. P47: a coach's "Add to calendar" link shows a child's name and place to anyone who has it, for a day: make it
     shorter? Recommended: yes, one hour.
  43. Answered, 24 Dec: as recommended. P48: shall parents get a "Payments" page, with every charge and refund on its day and a total for each month?
     Today a package they bought is in no list. Recommended: yes.
  44. P49: an old student signs in with a new email and has an empty second account: may staff move the credit over?
     Recommended: yes, after a code sent to the old email. **Answered on 25 Dec 2026: Yes, after a code, #1596.**
  45. Answered, 24 Dec: as recommended. P50: two students swap their times with each other. Give the coach "Swap with...", which both accept?
     Recommended: yes, after the launch.
  46. Answered, 24 Dec: as recommended. P51: a student whose only coach said no has an empty Home. May it offer "Find a coach"? Recommended: yes, only
     while no coach has said yes to them.
  47. Q45: on 23 Dec one new public warning about a library stopped every change. Give such warnings a check of their
     own? Recommended: yes, if somebody looks at it each day.
  48. Answered, 24 Dec: as recommended. Q46: three things in the old app don't come over: the coaches' own words on 26 packages, 6,904 old notices, and
     students' photos. All right? Recommended: yes to all three.
  49. Answered, 24 Dec: as recommended. Q47: somebody has neither a Google nor an Apple account: may they sign up with a code sent to their email?
     Recommended: yes, after the launch if it isn't small.
  50. Answered, 24 Dec: as recommended. M174 (money): staff choose "Charge it after all" for a student whose account is closed or switched off, so
     nothing can be charged: stop them, or warn them? Recommended: warn them.
  51. Answered, 24 Dec: as recommended. M175 (money): a disagreement gives an hour back as credit, but that coach has left HiCoach: pay it back as
     money? Recommended: yes.
  52. Answered, 24 Dec: as recommended. M177 (money): a refund of S$40 was made by hand at Airwallex: does it come off the coach's wallet? Recommended:
     staff say so each time.
  53. Answered, 24 Dec: as recommended. M178 (money): HiCoach refunds S$40 the bank asked about, and the bank then takes the same S$40 anyway: does the
     coach give back S$40 or S$80? Recommended: S$40.
  54. Answered, 24 Dec: as recommended. M179 (money): staff make a lesson longer than its credit at short notice, and the student has no card: refuse
     that, or teach it and let the rest be owed? Recommended: teach it, and the rest is owed.
  55. Answered, 24 Dec: as recommended. M211 (money): HiCoach still has to pay a student S$80 back, and the student closes the account: may they?
     Recommended: yes, and their WhatsApp number stays until they are paid.
  56. Answered, 24 Dec: as recommended. M212 (money): a withdrawal seemed to have failed and was sent again, and both arrived: does the second one come
     off the coach's wallet? Recommended: yes, and staff are told.
  57. Answered, 24 Dec: as recommended. M213 (money): a student's place in a class isn't paid: may the coach read "Not paid yet" beside that student's
     name, without the reason? Recommended: yes.
  58. Answered, 24 Dec: as recommended. M214 (money): a lesson was taught, and the card that came over from the old app was refused: does the student
     owe it? Today it is neither charged nor owed. Recommended: yes.
  59. Answered, 24 Dec: as recommended. M215 (money): a student has less than zero hours in the old app: does HiCoach start them at zero? Recommended:
     yes.
  60. Answered, 24 Dec: as recommended. M216 (money): a lesson still to come costs S$0 in the old app, and HiCoach would charge the coach's rate: let it
     move as free? Recommended: yes.
  61. Answered, 24 Dec: as recommended. M218 (money): a payment for a package is still open, and the student pays for the same package through a second
     link: must the first be finished before? Recommended: yes.
  62. Answered, 24 Dec: as recommended. M219 (money): a package was paid, but the phone never showed it, and the student pays again through a second
     link: for how long does HiCoach refuse that? Recommended: 10 minutes.
  63. Answered, 24 Dec: as recommended. M220 (money): a parent buys a package and their child, who has a login, buys the same one: two payments, two
     packages. All right? Recommended: yes.
  64. P53: two parents separate, and nobody can take one of them off a child: may that parent leave, and may staff
     remove a parent? Recommended: yes to both. **Answered on 25 Dec 2026: Yes to both, #1565. Which proof, who may do it and how long the note is kept are still open.**
  65. P54: somebody loses the Google account they sign in with, and with it their lessons and credit: may staff change
     the email? Recommended: yes, after proof. **Answered on 25 Dec 2026: Yes. It waits for three details of his: which proof, whether one person is enough, and how long the record is kept, #1550.**
  66. Answered, 24 Dec: as recommended. P55 (money words): the Wallet says "Paid to your DBS / POSB account" before anything was paid: say "Withdrawals
     go to your ..."? Recommended: yes.
  67. Answered, 24 Dec: as recommended. P56 (money words): a lesson that is over shows S$90 charged and not what the coach got: add "You earned S$85.76
     after HiCoach's S$4.24 fee."? Recommended: yes.
  68. Answered, 24 Dec: as recommended. M181 (money rules): a student's card can't be held the day before. "Call it off" costs the coach nothing,
     but "Cancel" costs a penalty point: no point while the coach still has to choose? Recommended: yes, until
     they press "Teach it".
  69. Answered, 24 Dec: as recommended. M221 (money): a bank takes one payment back in two parts, S$50 and then S$40 of S$90. Each part counts alone
     today, so nothing is taken: count them together? Recommended: yes.
  70. Answered, 24 Dec: as recommended. Q48: run the server's tests once a night with the clock a year ahead, so that a test that would fail by
     itself later is found early? Recommended: yes.
  71. Answered, 24 Dec: as recommended. Q49 (privacy): HiCoach keeps every visit to a coach's booking page for ever, and the retention list doesn't
     say so: delete them after 2 years? Recommended: yes.
  72. Answered, 24 Dec: as recommended. Q50 (privacy): HiCoach deletes finished background work after 1 day, and the retention list says 7: correct
     the list? Recommended: yes, to 1 day.
  73. Answered, 24 Dec: as recommended. Q51: an answer to one of HiCoach's emails goes to an address nobody reads: send answers to
     hello@hicoach.app? Recommended: yes, if somebody reads that inbox.
  74. Answered, 24 Dec: as recommended. Q52: "A place opened, you're in" leaves a short time to cancel free. If that email is hours late: count from
     when it reached them? Recommended: yes.
  75. Answered, 24 Dec: as recommended. Q53 (privacy): Google's form asks with whom you share people's details. Google and Amazon only work for
     HiCoach: leave "Shared" empty for them? Recommended: yes, and wait for Airwallex's answer before the form is
     sent.
  76. Answered, 24 Dec: as recommended. Q54: somebody closes their account and comes back with the same email: may they? Today never. And a child
     added again starts without the old lessons: right? Recommended: yes to the first, and as built for the child.
  77. Answered, 24 Dec: as recommended. M222 (money rules): another price or place for a weekly class means ending it and starting a new one today:
     let the coach change it from a date, as for weekly lessons? Recommended: yes, told 14 days before and free to
     leave.
  78. Answered, 24 Dec: as recommended. Q55: somebody waited for one week of a class and got no place: tell them when that week has passed, and when
     a place for every week comes free? Recommended: yes, both.
  79. Answered, 24 Dec: as recommended. Q56: a child grows up and wants an own login, which starts empty today: all right for the launch?
     Recommended: yes, and decide the rest afterwards.
  80. Answered, 24 Dec: as recommended. M223 (money): if HiCoach's data ever has to be set back by some hours, payments are given back and taken
     once more, and Airwallex's fee is lost, about S$13.70 on S$400: who pays it? Recommended: HiCoach.
  81. Answered, 24 Dec: as recommended. Q57: any of the staff can give a student's credit a later last day, and no rule says when: set one?
     Recommended: yes, 4 weeks at most for illness or a coach who was away; longer only Joshua.
  82. Q58: an all-day event marked "Busy" blocks the day at Google and never on the iPhone: make both the same?
     Recommended: yes, it blocks the day. **Answered on 25 Dec 2026: Yes, #1537.**
  83. Answered, 24 Dec: as recommended. M224 (money): the place gets nearer after S$110 was held, and the lesson costs S$80: keep the larger hold? Joshua's rule says a new hold for the new amount.
     Recommended: yes, only S$80 is taken.
  84. Answered, 24 Dec: as recommended. M225 (money): a coach sets a holiday for one student over a class place that is too late to cancel free: charge
     it, as when the student sets it? Recommended: yes, unless the coach waives it.
  85. Answered, 24 Dec: as recommended. M226 (money): S$80 taken for a class that cost S$50, approved after the class: does the S$30 go back by itself?
     Recommended: yes.
  86. Answered, 24 Dec: as recommended. Q59: a coach's iPhone has sent no busy times for 3 days: tell the coach once? Recommended: yes.
  87. Answered, 24 Dec: as recommended. Q60 (privacy): a coach closes the account: delete the totals from their own calendar? Recommended: yes.
  88. Answered, 24 Dec: as recommended. Q61 (privacy): name those totals on the privacy page? Recommended: yes.
  89. Answered, 24 Dec: as recommended. Q62: somebody from the old app lost inbox and password: which proof, and who changes the email? Recommended:
     two things, and Joshua changes it.
  90. Answered, 24 Dec: as recommended. Q63: join two old accounts of one person? Recommended: no, not before the launch.
  91. Answered, 24 Dec: as recommended. Q64: mark one absent student in a group class? Recommended: no.
  92. Answered, 24 Dec: as recommended. Q65: a lesson is cancelled because the student has no card, and no notice reached the coach's phone: email the
     coach? Recommended: yes, only then.
  93. Answered, 24 Dec: as recommended. Q66: a coach's bank account is changed: email the coach? Recommended: yes, last 4 digits only.
  94. Answered, 24 Dec: as recommended. Q67: a lesson gets another place or time and no notice reaches the student: email them? Recommended: yes.
  95. Answered, 24 Dec: as recommended. Q68: six kinds of money news that nobody is told today: a notice in the app for each? Recommended: yes.
  96. Answered, 24 Dec: as recommended. M227 (money): the coach never came to a class and the student didn't press the button before it ended: may they
     report it for 48 hours, as for a lesson? Recommended: yes, for their own place, and staff decide.
  97. Answered, 24 Dec: as recommended. Q70 (money): a lesson booked and given in hours that are lost when the data is set back: who pays the coach?
      Recommended: HiCoach.
  98. Answered, 24 Dec: as recommended. Q69: take out what is left of monthly payments for classes? Recommended: yes, after the opening.
  99. Answered, 24 Dec: as recommended. M231 (money): the whole hour went back as credit: may staff still give back the S$10 distance charge?
      Recommended: yes, staff decide.
  100. M232 (money): the rain credit is used and the lesson was never paid: may staff let go of the part that the used credit doesn't cover?
      Recommended: yes, staff decide. **Answered on 25 Dec 2026: Yes, #1613.**
  101. Q71: may Claude fetch Apple's own logo for "Continue with Apple" from Apple's address? Recommended: yes.
  102. #1245 (money): the faster hourly renewal of packages went in before the answer: keep it? Recommended: yes.
  103. Q72: "Accept" in place of "Confirm" on a lesson card in a chat? Recommended: yes. **Answered on 25 Dec 2026: Yes, #1662 and #1693.**
  104. Q73: who may start a chat with a coach? Recommended: anyone signed in, as built.
  105. Q74: somebody who signs in only with Google or Apple loses the phone: may staff sign it out without cancelling a lesson? Recommended: yes. **Answered on 25 Dec 2026: Yes, #1624.**
  106. M234 (money): staff made the coach pay back S$40 by hand, and HiCoach then wins a dispute about the lesson: S$36.12 or S$76.12 for the coach?
      Recommended: S$36.12, the staff's decision stands. **Answered on 25 Dec 2026: S$36.12, #1785.**
  107. Q75: Claude's login at Amazon ends on 15 Jan 2027, before the night can be: may it work until two weeks after the night? Recommended: yes.
  108. Q76: ask whoever runs the old app to switch on its "Update required" screen on the night? Recommended: yes.
  109. Q77: a coach is ill and cancels the day: may staff take the penalty points off? Recommended: yes, for illness, once in 3 months.
  110. Q78: staff can't cancel one day for a coach who is in hospital: build a button? Recommended: yes. **Answered on 25 Dec 2026: Yes, #1665.**
  111. Q79 (credit): rain is reported and then the lesson is moved: does the move close the report? Recommended: yes. **Answered on 25 Dec 2026: Yes, #1658.**
  112. Q80: a moved person has neither a name nor a WhatsApp number: which is asked first? Recommended: the name, as built.
  113. Q81 (money): the first payout to a replaced bank account waits at least 3 days? Recommended: yes. **Answered on 25 Dec 2026: Yes, #1681.**
  114. Q82: one email when an account is closed? Recommended: yes. **Answered on 25 Dec 2026: Yes, #1907.**
  115. M235 (money): a lesson paid in the old app is cancelled in HiCoach before it starts: what does the student get? Recommended: the money back, by hand in Stripe. **Answered on 25 Dec 2026: The money back, #1695.**
  116. M236 (credit): a lesson comes back after a holiday when half of its credit is spent and the last day has passed: does the other half still pay? Recommended: yes. **Answered on 25 Dec 2026: Yes, #1703.**
  117. M237 (tax): a bank takes a whole payment back and one hour is paid again: what does the coach's yearly statement say? Recommended: what was really kept. **Answered on 25 Dec 2026: What was really kept, #1708.**
  118. Q83 (privacy): how does a coach get the Verified Coach mark? Recommended: a short video call, and no picture of an ID is sent or stored. **Answered on 25 Dec 2026: A video call, #1730.**
  119. M238 (money): staff marked money taken by a fault as settled: may it still pay for something later? Recommended: no.
  120. M239 (money): the cards were stopped, and a lesson took place, or was cancelled late, without a card: is it owed? Recommended: yes to both. **Answered on 25 Dec 2026: Yes to both, #1725 and #1853.**
  121. M240 (money): S$80 was taken by a fault for a lesson that is then cancelled free: back to the card? And if the coach was there after all, does it pay for the lesson? The same for a class that is counted again after a refund the bank turned down. Recommended: yes to all. **Answered on 25 Dec 2026: Yes to all, #1891.**
  122. M241 (money): a package that the student's booked lessons use up at once: does "Renew automatically" start on or off? Recommended: off. **Answered on 25 Dec 2026: Off, #1735.**
  123. Q84 (privacy): how long two small records are kept. Recommended: until the account closes or signs out everywhere, and 1 year.
  124. Q85: save a card for something already booked while HiCoach is closed for a short while? Recommended: yes. **Answered on 25 Dec 2026: Yes, #1718.**
  125. Q27, second part: one email to somebody who accepts a lesson link and has no app? Recommended: yes. **Answered on 25 Dec 2026: Yes, #1729.**
  126. M133, second part: ask somebody who joined the new app and has no card, 6 days before the lesson? Recommended: yes. **Answered on 25 Dec 2026: Yes, and for a class too, #1895 and #1908.**
  127. The email test, step V2 in `docs/deploy/joshua-steps.md`: did both emails arrive?
  128. Q86 (privacy): staff switched somebody off, and the account is closed 3 years later: keep the id of their Google or Apple sign-in, only to refuse them? Recommended: yes.
  129. M242 (money): a bank took money early for an open lesson link, the coach moves the lesson further away, and somebody else accepts it: do they pay the new distance charge? Recommended: yes. **Answered on 25 Dec 2026: the coach decides, #1781.**
  130. M243: a card is replaced in the moment its package renews: is the new card asked once? Recommended: yes. **Answered on 25 Dec 2026: Yes, once, #1887.**
  131. M244 (money): a student reports that the coach missed the class, nobody pays, and then the coach turns out to have been there: does only that student pay? And with rain, only for the time played? Recommended: yes to both. **Answered on 25 Dec 2026: Yes to the second part, #1889. The first part is still open.**
  132. M246 (money): an hour came back for 4 weeks, and then the coach leaves: money or credit, when she hasn't used it and when she has? Recommended: money in both cases. **Answered on 25 Dec 2026: Money, also when the hour comes back only after the coach has left, #1888 and #1892.**
  133. M247 (money): the cards were stopped over a lesson's deadline, and the bank then wants an approval: until 12 hours before the lesson? Recommended: yes. **Answered on 25 Dec 2026: Yes, #1877.**
  134. M250 (money): HiCoach still holds S$30 of a payment and refunds S$30 because the bank asks: does it come out of those S$30, and not off the coach? Recommended: yes. **Answered on 25 Dec 2026: Yes, #1898.**
  135. M114 again, with the true words (money): a lesson that is on while the move runs, and no card came over: may HiCoach ask for the money afterwards? Recommended: yes.
  136. M142, side question (money): the hour comes back as credit: does HiCoach's code stay used? Recommended: yes. **Answered on 25 Dec 2026: Yes, it stays used, #1897.**
  137. Q87: a parent has taken over a login: move it to an email of the parent's own? Recommended: yes. **Answered on 25 Dec 2026: Yes, #1896.**
  138. Q88: one email about moved credit that ends soon? Recommended: yes. **Answered on 25 Dec 2026: Yes, #1894.**
  139. Q89: a sentence for parents in the message before the move? Recommended: yes.
  140. Q90 (money): lessons whose payment failed in the old app: does the check on the night list them, and you settle them as before? Recommended: yes. **Answered on 25 Dec 2026: Yes, #1905.**
  141. Q91: a parent's moved lessons stay under the parent's own name: fine for the opening? Recommended: yes.
  142. Q92 (privacy): students in a group class see the coach's WhatsApp number too: shall the words say so? Recommended: yes.
  143. Q38: may Claude write the one file in `.github/workflows` that the check of the iPhone app needs? Recommended: yes.
  144. Who approves payouts, who reads WhatsApp and hello@hicoach.app every day, and who makes the coaches' statements of old-app earnings, by which day? Recommended: a name for each.
  145. The words for the terms, the privacy policy, the website and the list of what is kept: old and new are on the answer page. Also "for our tax and accounting records" in place of "because the law requires it"? Recommended: yes.
  146. D91 to D99: nine matters of taste.
  147. P57 (privacy): does a child's other parent read that the paying parent's bank took the money back, or that HiCoach is asked to settle some of it? Recommended: no, only what was charged to whose card. **Answered on 25 Dec 2026: No, only that the payer's card was charged, #1903.**
  148. M251 (money): the coach calls a lesson off for the weather while the cards are stopped (Q29), and the student has no card: does the student owe it? Recommended: yes, and the hour of credit waits until it is paid. **Answered on 25 Dec 2026: Yes, #1890.**
  149. Q93 (privacy): a bank asks about one place in a group class: does the page staff send it name the other students? Recommended: no, only the student it asks about. **Answered on 25 Dec 2026: No, #1938.**
  150. D101 to D128: twenty-eight more small things, seen on 25 and 26 Dec. #2033, codes and notices while Airwallex is silent: **Answered on 25 Dec 2026: Yes.**
  151. Q20: a page with each month's figures. **Answered on 25 Dec 2026: Yes, once his bookkeeper has looked at the figures, #1558.**
  152. Q15: the five rules for the staff (`docs/staff-rules.md`). **Answered on 25 Dec 2026: Yes, #1538.** Still open: the two amounts, whether half goes back when nothing shows who is right, and the lawyer's questions.
  153. M60, again (money): a student with unused credit wants to close their account: may they give the credit up? Apple's rule is that nobody should have to write to anybody to delete an account. Recommended: yes, by typing a word; nothing is paid back, and the coach gets what he would get if the credit had expired unused. **Answered on 25 Dec 2026: Yes, #2000, and it is in.**
  154. M264: should a student read the coach's weather rule before booking? Recommended: only when the coach chose "Whole lesson". **Answered on 25 Dec 2026: Yes, only then, #1995, and it is in.**
  155. Q94: eight more small changes to his message before the move? Recommended: yes, all eight.
  156. Q95: could coaches connect a Google or other calendar in the old app? No recommendation: only he can say.
  157. M265 (money): staff send back too much for a place in a group class: does HiCoach make it up to the coach? Recommended: yes, as for a lesson (M140). **Answered on 25 Dec 2026: Yes, #2006.**
  158. M267 (money): may somebody who approves payouts take "Settled" back when it was the wrong line? Recommended: yes. Built, waits for his yes: #2046.
  159. M268 (money): staff mark the wrong person as paid, or the wrong class as held: what do they do? Recommended: tell him the same day; the handbook says so (#2046).
  160. M269 (money): does "Approve and send" send a failed payout again to a bank account that the coach hasn't changed? Recommended: no, it waits; "Send again now" stays. Not built.
  161. M270 (money): the student reports rain, the coach says no, and staff believe the student: what goes back? Recommended: money to the card for the time not played, off the coach, as the button does today. Not decided.
  162. M271 (money): a student gave up credit by closing, and staff remove the coach later: does the money for those hours go back too? Recommended: yes, as today. Nothing to build.
  163. M272 (money): a code for "the first lesson only" on a weekly lesson whose first lesson credit pays in full: refused, so the student keeps it? Recommended: yes. Not built.
  164. M273 (money): may staff accept a bank's question about a package and give part back at Airwallex? Recommended: no, always answer the bank. Not built.
  165. M274 (money): a coach says after the move that the old app still owes them. Recommended: Joshua looks in Stripe and pays by bank transfer. Nothing to build.
  166. P61: is the company registered for GST, and what do staff say when somebody asks for a tax invoice? No recommendation: only Joshua knows.
- The booking and payment sweep (22 Dec 2026). Each is built on the cautious side or left as it was.
  1. Answered: owed. A late cancellation whose card says no. Lisa cancels a S$80 lesson 3 hours before it, nothing was
     held, and her
     card is declined. Reply "owed" (built: she pays before booking again) or "drop it" at the end of the day, your 7
     Dec rule. Recommended: owed.
  2. The same with no saved card at all. The page says she pays S$80, but nothing can be charged. Reply "owed" to
     record it, or "leave it". Recommended: owed.
  3. S$80 is held, the coach sets a far place during the lesson, and the card refuses the new S$110. Reply "all owed"
     (built: S$110) or "take the S$80" and leave S$30 owed. Recommended: take the S$80.
  4. A new distance charge set once the lesson has started. Reply "charge it" (as today) or "no". Recommended: no.
  5. A lesson paid with credit, and less than 24 hours before it the coach picks a place S$30 further away. If the
     parent's card refuses the S$30, the whole lesson is cancelled today, while for a lesson paid by card the coach is
     asked what to do. Reply "ask the coach" or "leave it". Recommended: ask the coach.
  6. Answered: leave it. A package that renews while another still has hours. Lisa has two packages with Daniel, books
     the last hour of
     one and pays S$750 for its renewal with 5 hours of the other unused. Reply "wait" to renew only once all her
     hours with Daniel in that sport are booked, or "leave it". Recommended: wait.
  7. A promo code with PayNow. Reply "allow", with the code given back when the PayNow code isn't paid within 30
     minutes, or "card only" (built). Recommended: allow.
  8. A coach is removed more than 90 days after a PayNow purchase, when Airwallex can't send the money back. Reply "by
     hand" for HiCoach to pay by bank transfer and mark it done, or tell me another way. Recommended: by hand. It is M262
     in `docs/decisions-to-check.md`.
  9. A coach is removed while a PayNow code is open, and the student then pays. Reply "send it back" or "credit"
     (built). Recommended: send it back. For a paused package or a cancelled link the credit stays.
  10. A saved card that has expired, with lessons booked. Home on hicoach.app says so. Reply "tell them" to also send a
     notice about a week before the card is needed, or "no". Recommended: tell them.
  11. Answered: no email. "Your package renewed", "1 hour left" and "didn't renew" are told in the app and on Home,
      and not by email. Reply
     "email" to also email when money was taken, or "no". Recommended: email.
  12. Credit that comes back can go straight to the next lesson booked with that coach. The page then says "1 h of
     credit went back to your credits." and the balance still reads 0 h. Reply "say so" to add where it went, for the
     student and the coach, or "leave it". Recommended: say so.
  13. After a change of card, a lesson already held stays on the old one. Reply "say so" to show it on "Your card", or
     "leave it". Recommended: say so.
  14. How long someone stays signed in on hicoach.app. Today a browser can drop it when it is closed. Reply "90 days" or
     another length. Recommended: 90 days. It is a privacy choice, because of shared computers.
  15. The student app with no signal. Reply "keep a copy" for Home and Lessons to show the last copy with "Last updated
     8:45 am", as the coach's do, or "leave it". Recommended: keep a copy, after launch.
- Small gaps found when the spec was read against the code (22 Dec 2026). Nothing is built for these until you
  answer.
  1. Answered: build it, as for a lesson. Whether one report gives money back to everyone is still open. A group class
     where the coach doesn't turn up. A student can report this for a lesson, but not for a class. The
     class charges each student when it ends. Example: 4 students paid S$25 each, and Daniel never came. Today they
     can only write to HiCoach, and staff give the money back by hand. Reply "build it" for the same button as on a
     lesson. Then say if one student's report should give money back to all 4 students ("everyone", recommended,
     once Daniel accepts it or staff agree) or only to the student who reported ("reporter only").
  2. Answered: students too, as for a lesson. Rain during a group class. Only the coach can say that weather stopped
     it. Reply "students too" to let a student
     report it, as for a lesson, or "coach only" (recommended) to leave it.
  Points 3 to 8 were checked against the code and your answers again on 23 Dec 2026: 3 to 7 are open, 8 is settled. In
  `docs/decisions-to-check.md` 3 is M169, 4 is M170, 5 is M171, 6 is Q40 and 7 is Q41: answer them there.
  3. The price of one lesson. A coach can change their hourly rate, but not the price of one lesson that is already
     booked. Example: Daniel wants to give Marcus tomorrow's S$80 lesson for S$60. Reply "lower only" (recommended:
     the student needn't agree, and the card pays the lower price), "both ways" (a higher price waits for the student
     to agree), or "no".
  4. When the bank stops HiCoach using a saved card. The student isn't told, and Home doesn't say so, as it does for a
     card that has expired. Each lesson the card should pay for is then cancelled 24 hours before it starts (or
     earlier, when the coach's free cancellation ends earlier), and the student hears about it only then. Example: Marcus's bank does it on Monday, and his lesson on Saturday at 9 am is
     cancelled on Friday at 9 am. Reply "tell them at once" (recommended), so that he can add another card in time, or
     "leave it".
  5. When staff settle an unpaid lesson: they mark it paid, or HiCoach pays the coach for it. Nobody gets a notice. The
     lesson's own page says that it is paid. Reply "tell the student" (recommended, only when it is marked paid, because
     that is when they can book again), "tell both" or "tell nobody".
  6. Reports and disagreements. A reported chat, coach or review, and a disagreement about a lesson, wait in the admin
     panel, and no staff member gets an email. Faults do email staff once the live server's alerts are on
     (`docs/deploy/live.md`). Reply with the email address that should get them, and "at once" (recommended) or "once
     a day".
  7. Files on a disagreement aren't checked for viruses. Only the two sides and staff can open them, and only photos
     and PDFs are taken. Reply "fine" (recommended for launch) or "check them", which needs a paid service.
  8. Settled: nothing to add. Nobody types a card on the lesson link page. Its button opens "Your card", which says
     "Only cards issued in Singapore are taken." before a card is typed.
- Two parents and one child in a weekly class (built 22 Dec 2026). Two things are open:
  1. Lisa books Chloe into the class every week and gives up Wed 16 Dec, and Tom adds Chloe back for that day.
     Then Lisa cancels the entire series. Today Tom's week goes too: nothing is charged, and he isn't told. If
     she cancels while his bank is still approving, he keeps it. Reply "keep" for Tom to keep his week either
     way, or "cancel and tell him". Recommended: keep, because he booked and pays for that week himself.
  2. Lisa cancels the entire series, then Tom books Chloe in every week, while Lisa's card is still held for one
     week. Built: that week stays Lisa's, and Tom pays for all the others. Reply "yes" to keep it, or "Tom" for
     him to take over that week too. Recommended: yes.
- Anonymous reviews (built 22 Dec 2026) need a sentence in the terms and one in the privacy policy before
  launch, as you decided on 21 Dec. Neither page has been changed. Reply "yes" to use these, or send your own:
  1. Terms: "You can post a review of a coach anonymously. Your name is then hidden from the coach and from
     everyone else who uses HiCoach, but HiCoach's staff can still see who wrote it."
  2. Privacy policy: "If you post a review anonymously, we hide your name from the coach and from everyone else
     who uses HiCoach. We still keep a record of who wrote it, and HiCoach's staff can see it. A coach may still
     be able to guess from what you write or when you post it."
- A package payment is taken once (built 22 Dec 2026). Two things are open:
  1. Money that goes back by itself (the late payment of a try that was given up, or the first of two people
     buying through one link). The student isn't told. Reply "tell them", with the words if you have any, or
     "no". Recommended: tell them, by email: "S$955 is going back to your card. It was for a package payment
     that didn't go through."
  2. A student paid, Airwallex's answer was lost, and the coach was switched off or removed before HiCoach heard
     of it. The student now gets the credit, which nobody can book with, as they would had the answer arrived
     in time. Reply "refund" to send the money back at once instead, or "keep". Recommended: refund.
- The sign-in log (built 22 Dec 2026). Two things are open:
  1. The privacy policy doesn't say that HiCoach keeps a record of sign-ins for 1 year. Your retention policy does.
     Reply "add it" to have a sentence written for you to read, or "leave it". Recommended: add it before launch.
  2. The log says who, when, how and where, and nothing else. An internet address and failed tries would help
     staff look into a stolen account, but they are more personal data. Reply "add addresses", "add failed tries",
     "both" or "no". Recommended: no for now.
- Removing a coach whose students bought hours in the old app. The import has no card payment for those hours, so
  the money can't go back to a card by itself, and today nothing goes back: staff see "from a package with no
  payment on record" on the coach's page and settle it by hand. Should HiCoach pay the student what the hours were
  worth, for example by PayNow, and should it come off the coach's wallet? Reply "pay by hand", with who bears it, or
  "no". Recommended: pay by hand, from the coach's wallet first, as for hours bought in v2.
- A package dispute that HiCoach wins after the credit's last day. While a student's bank has a package's money the
  student can't use the credit. If HiCoach wins after the credit has expired, the coach gets the money, because
  expired credit is the coach's. For example, Sarah pays S$955 for 10 hours, her bank takes it back, the hours
  expire on 12 Jan and HiCoach wins on 10 Feb: the coach gets S$915.12 for hours Sarah couldn't use, also when
  HiCoach has removed that coach meanwhile. Reply "coach", "student" (the money goes back to Sarah) or "extend" (she
  gets the days back that the dispute took). Recommended: "extend", and "student" if the coach is removed.
- "Verified" on coaches who move from the old app. The old app marks some coaches "verified", and the import
  gives them the badge. Your rule of 21 Dec says "Verified" needs an ID and a coaching certificate checked. Did
  HiCoach check both for them? Reply "keep" if so, "ID only" if only the ID was checked, or "take away" to have
  them start without a badge until staff have checked. Until you answer they keep it, with the older line
  "HiCoach has checked this coach.", and their admin page asks staff to check. Recommended: take away, because
  the badge is a public promise. A coach without it can't offer "Paid upfront" packages until staff check them or
  a student has used every hour of a package.
- A coach closing their own account (built 22 Dec 2026). Each is built on the cautious side, which moves no
  money and deletes nothing extra, until you answer:
  1. Answered: yes. The wallet. "Paid on the next Sunday as usual" is built as HiCoach asking for the withdrawal in the
     coach's name when they close, and every hour after for money that arrives later, because only the coach
     can ask for a payout and a closed coach can't sign in. Staff still approve it with the Sunday payouts.
     Reply "yes" to keep it, "by hand" for staff to pay closed coaches themselves, or "once" to pay only what
     was there at closing. Recommended: yes.
  2. Answered: yes. Earnings still pending, and any lesson or class that ended less than 48 hours ago, stop a coach
     closing
     until the 48 hours a student has to disagree are over. Reply "yes" to keep it, or "let them close" and the
     hourly run pays the money later. Recommended: yes, until it is decided who answers a disagreement for a
     coach who has left.
  3. Answered: yes. Requests waiting for the coach, and lesson links, new times and package links the coach sent that
     nobody
     has answered, stop a coach closing. Reply "yes" to keep it, or "close them" to decline and cancel them all
     when the coach closes. Recommended: yes.
  4. Answered: yes. A payout on hold or turned away by the bank, and money in the wallet with no bank account, stop a
     coach
     closing. Reply "yes" to keep it, or "allow" and staff settle it after. Recommended: yes.
  5. Credit that didn't come from a package payment (given back for weather, by the coach or by HiCoach) stops
     a coach closing, and removing the coach doesn't pay it back either, so that coach can only leave once staff
     have settled it by hand. Settled for removing a coach (small choice 18, 21 Dec 2026): it isn't paid back.
     Still open: should it stop a coach closing?
  6. A card payment a student has disputed with their bank, and a late charge a student hasn't paid, do not
     stop a coach closing. Should either?
  7. Privacy: closing deletes the photo, the showcase video, the password, the sign-in tokens and the calendar
     connection, which is the retention policy's "at once" list. The WhatsApp number, the bio, the bank
     account record (bank and last 4 digits) and the Google or Apple sign-in ids stay. Should any of those go
     too? That is a change to `docs/data-retention.md`, which is yours.
  8. Can a coach who closed come back? As built, no: signing up again with the same email is refused with "This
     account has been closed. Write to HiCoach if you have a question about it.", and nothing in the admin panel
     opens the account again.
  9. A coach whose login is also a student's or a parent's. Built 22 Dec 2026, with a student closing their
     account: the login closes once, from either app's screen, and only when the coach's side and the
     student's side are both clear. The other choice is two closings, one for each side. (Before that, such
     a coach couldn't close in the app and was told to write to HiCoach.)
  10. The sentences: "This account has been closed. Write to HiCoach if you have a question about it.", "Ben
      is no longer on HiCoach. You can still read this chat, but no new messages can be sent.", and the Close
      your account screen (`docs/api/examples/coach_account_closure_ready.json`).
  11. A payout the bank turns away after the coach closed has no way back to the coach: they can't sign in to
      correct the bank account. Staff see it on the Payouts page and nothing else happens. Who contacts the
      coach, and how is it paid?
  12. A chargeback, or a disagreement decided for the student, after the coach closed takes the closed coach's
      wallet below zero. Nothing collects it, so HiCoach carries the amount. Is that accepted, or should
      something be held back when a coach closes?
  13. HiCoach asks for withdrawals in the coach's name, when they close and every hour after, though the coach
      asked for none of them (question 1 is the same fact, seen from the money side). The Close your account
      screen tells the coach "The S$240 in your wallet is paid to your DBS / POSB account ending 4321 on Sun 13
      Dec, as usual." Is that line enough as the coach's agreement, or should the terms say it?
  14. Credit that reaches a student after the coach closed (a package paid for as the coach closed, credit
      given back after a disagreement, or a package dispute HiCoach wins after closing, which gives the
      student's credit back) is not paid back by itself. The coach's wallet is not paid out while
      package credit is unused, the admin panel's Payouts page lists the coach at its top under "Closed
      and removed accounts that need you", and staff pay the student back by removing the coach from the coach's page.
      Reply "yes" to keep it, or "pay back at once" to have it go back without staff.
  15. If Google can't be reached when a coach closes, HiCoach forgets its calendar tokens at once all the
      same, as the retention policy asks, and its access stays listed in the coach's Google account until they
      remove it there. Nobody holds a key to it. Reply "yes" to keep it, or "keep trying" to hold the token
      until Google has confirmed.
  16. Credit a student bought as the coach closed, if nobody removes the coach. Example: a S$955 "Paid per
      lesson" package is paid as the coach closes. The student can't book with it. If staff never remove the
      coach, the credit reaches its last day a year later like any other credit, and what expires is the
      coach's: the next hourly run asks for S$915.12 to be paid to the closed coach, and the student gets
      nothing back. Nothing about expiry is changed here. Recommended: staff remove the coach within the week,
      prompted by the Payouts page. The other choice: such credit is refunded to the card by itself when the
      coach closes.
  17. Money that reaches a closed coach who has no bank account. An empty wallet needs no bank account to
      close. If money arrives later (a student pays an unpaid lesson, a dispute is won), it can't be asked
      for: it stays in the wallet, and the Payouts page lists the coach with the amount and the reason.
      Nothing more is built. How is that coach paid? (Question 11 is the same for a payout the bank turns
      away.)
- A student or parent closing their account (built 22 Dec 2026; `docs/requirements.md`, "A student or parent
  who leaves", points 1 to 18). You have not answered these eleven questions, so each is built on the
  cautious side, which moves no money and deletes nothing extra. You can change any of them:
  1. Unused package credit: stop them closing until it is used or expired, pay it back as removing a coach
     does (each hour's value, without the fee), or let them give it up with a typed confirmation? Built:
     it stops them. The screen says how much credit with which coach, and "Use it first, or write to
     HiCoach." Closing pays nothing back and takes nothing away.
  2. Booked lessons, weekly lessons and class places: stop them closing, cancel under the usual rules (so a
     late one is charged), or cancel free? Built: they stop them, as for a coach. So do a lesson or class
     still being charged, and any lesson or class that ended less than 48 hours ago, because a person who
     has closed can't sign in to report a problem with it.
  3. Money owed (an unpaid charge, a card that couldn't be held): stop them closing until it is paid?
     Built: money owed stops them. So do a weather or no-show report the coach hasn't answered, a
     disagreement HiCoach hasn't decided, and a payment they disputed with their bank that the bank hasn't
     decided. A card that couldn't be held leaves nothing owed, since the lesson is cancelled at once.
  4. The saved card: delete it and its record at Airwallex at once, and keep the payment records? Built:
     closing takes away HiCoach's permission to charge the card at Airwallex and keeps the payment records.
     If Airwallex can't be reached the account still closes, and HiCoach tries again every hour. The card's
     own record (brand, last 4 digits, expiry) and the customer record at Airwallex are kept: see the
     privacy questions below.
  5. Children: are a parent's child profiles deleted, or kept on their lessons for 7 years? If a second
     parent is linked, does the child stay with them, and who pays from then on? Built: nothing about a
     child is deleted or changed. A child with another parent linked stays with that parent, and whoever
     books pays, as before. Nobody can open the profile of a child with no other parent. How long that
     profile is kept is yours to decide: see the privacy questions below.
  6. Waiting-list places and requests still waiting: cancel them when the account closes? Built: yes, with
     lesson links and package links sent to them. Nobody is charged, and their packages stop renewing.
  7. Chats: does the coach keep reading them, as a student does a closed coach's? Built: yes, read only,
     with "Sarah is no longer on HiCoach. You can still read this chat, but no new messages can be sent."
  8. Reviews the student wrote: stay with the name, stay as "A former student", or go? Built: they stay
     as "A former student".
  9. Credit given back by HiCoach or a coach, which has no price: given up, or does it stop them closing?
     Built: it stops them, like credit they paid for.
  10. A login that is both a coach and a student: must both sides be clear, and is it one close or two?
      Built: one close of the login, from either app's screen, and both sides must be clear.
  11. Apple asks for a way to delete the account inside the student app. Built: "Close your account" is the
      last row of the app's Account screen and opens inside the app. Closing is not the same as deleting
      everything: what is deleted at once and what is kept follows the retention policy. Whether Apple
      accepts that is not tried.
- A student or parent closing their account: what is left for you (22 Dec 2026). The first five are privacy
  or the retention policy, which are yours alone, and nothing was decided for you. Each was left as it was:
  1. Answered (P2, 24 Dec 2026) and in (#1803): when a child's last parent closes, the child's birth year is
     deleted, and the name stays with the lessons.
  2. The saved card's own record (brand, last 4 digits, expiry) and the customer record at Airwallex. Both
     are kept at closing, because payment records point at them and the policy's "at once" list doesn't
     name them. Should they go, and should the policy say so?
  3. "Remove the person from search and from other people's lists" (the policy, "Closed accounts", point 1).
     A closed student stays in their coaches' Students lists with their past lessons, as a switched-off
     student does. Should they leave those lists, and what does the coach then see for past lessons?
  4. Answered (P1, 24 Dec 2026): the WhatsApp number and the Google or Apple id go at closing. The name and
     email stay on the lessons and money records.
  5. The words on the screen about what HiCoach keeps come from the retention policy ("for 7 years, because
     the law requires it"). They are the coach screen's words, unchanged. Please read them once as a
     student would.
  6. Credit that reaches a closed student later (for example a package whose payment the bank took as they
     closed). Nothing pays it back by itself. HiCoach is told every hour and the Payouts page lists the
     person. If staff do nothing, it runs to its last day like any other credit, and what expires on a
     "Paid per lesson" package goes to the coach. Should it be refunded to the card instead?
  7. An open card dispute stops the person who pays from closing, and doesn't stop a coach (coach question
     list above). Is that the right way round?
  8. A closed student can't come back, as a closed coach can't (question 8 in the coach list).
  9. Nothing in the admin panel ends one student's credit. So a person with a leftover hour (for weather, say)
     who writes to HiCoach can't be helped: they can close only when it is used or past its last day, up to 52
     weeks. Credit that reaches a closed student later stays on the Payouts page until its last day, even once
     you have settled it with them, and what is left of a "Paid per lesson" package then goes to the coach.
     Should staff be able to end a student's credit, and what happens to its money: back to the card, to the
     coach, or kept by HiCoach? Recommended: yes, paid back to the card the way
     removing a coach does.
- A student disputing a package payment with their bank (built 22 Dec 2026, `Packages::Chargeback`; spec,
  "Chargebacks"). Your words of 21 Dec fix the main rule. Ten things about the money they don't say. For each,
  the version built is the one that moves nothing extra. The example throughout: 10 hours of tennis for S$955,
  fee S$39.88, the coach's share S$915.12, so S$91.51 an hour; 4 hours used when the bank takes the payment.
  Reply with the number and the letter, or "keep all".
  1. When the credit is taken. You said "if the bank rules against us". A chargeback takes the money from
     HiCoach before the bank has ruled. (a) Built: the unused credit and the coach's S$549.08 are taken at the
     chargeback, as a lesson's money is, and go back if the dispute is won. (b) Take nothing until the dispute
     is lost for good; until then HiCoach is out the S$955 and the student can still book with credit whose
     payment is gone. Recommended: (a).
  2. What a used hour is owed at. (a) Built: the coach's share, S$91.51, so S$366.04 for 4 hours, from "one
     credit is worth the coach's share". (b) The price paid, S$95.50, so S$382. With (a) HiCoach loses its
     S$39.88 fee. Recommended: (a).
  3. Credit a booked lesson already holds. Say 2 of the 6 unused hours are booked. (a) Built: the lessons stay,
     the coach pays back S$366.06 for the 4 free hours now, and each booked lesson that is taught adds S$91.51
     to what the student owes (S$549.06 in all). (b) Cancel those lessons free when the bank takes the money, so
     their credit is taken too and the coach pays back S$549.08. (c) Keep the lessons and put them on the
     student's card. Recommended: (b), since each lesson taught to someone who has just taken a payment back is
     more for HiCoach to collect.
  4. Unused credit past its last day. Say the 6 unused hours had expired before the dispute. (a) Built: expired
     credit is the coach's, as always; the coach pays back nothing, the student owes S$366.04, and HiCoach is out
     S$549.08 and its fee. (b) The student owes for it too, S$915.12 in all. (c) The coach pays it back.
     Recommended: (b).
  5. A dispute of only part of the payment, say S$500 of the S$955. (a) Built: it is recorded, nothing moves,
     and the Disputes page tells staff to settle it by hand. (b) Take unused credit up to the disputed amount.
     Recommended: (a) until one is seen.
  6. How the student pays what they owe. (a) Built: no card is tried ("Pay now" and adding a card leave it
     out); they pay HiCoach another way and staff mark it "Paid to HiCoach". (b) "Pay now" charges their card.
     Recommended: (a), since a card whose owner has just disputed a payment may be disputed again.
  7. A dispute won after the student paid what they owed. HiCoach then has the S$955 back and their S$366.04.
     (a) Built: the payment stays on record and the Disputes page says "look at it by hand"; nothing is
     refunded by itself. (b) Refund it to them by itself. Recommended: (a); staff send it back by hand.
  8. Money already refunded to the card. The coach was removed, so S$549.08 for the unused credit went back to
     the student's card ("A coach who leaves"). The student then disputes all S$955 and the bank takes it: they
     have the S$549.08 twice. (a) Built: nothing more is taken by itself; the student owes S$366.04, and the
     Disputes page says "S$549.08 of this payment was already refunded to the card: it is not in what the
     student owes, settle it by hand". (b) The student owes it too, S$915.12 in all. (c) It comes off the coach
     again. Who bears it is yours to decide. Recommended: (b).
  9. Other packages that renew by themselves. A student who owes can't buy a package (`Packages::Buy` refuses),
     but another package they already hold with auto-renew on still renews on the same card, as it does for a
     student who owes for a lesson. (a) Built: left as it is. (b) No renewal while the student owes for a
     disputed package. Recommended: (b).
  10. Airwallex's fee for a dispute (its amount isn't known yet, open decision 2). (a) Built: HiCoach bears it,
      as for a lesson's dispute. (b) It is added to what the coach pays back, or to what the student owes.
      Recommended: (a) until the amount is known.
- Promo codes, "new students only" (rule 13) on a HiCoach code: does "new" mean new to HiCoach (never booked a
  lesson with any coach) or new to the coach being booked? Recommended: new to HiCoach, since HiCoach pays for
  the code to bring a student in. On a coach's own code it means new to that coach. Until you answer, a HiCoach
  code has no "new students only" box. Reply "new to HiCoach" or "new to the coach".
- Promo codes: only the staff who approve payouts can make or stop a HiCoach code (built that way, 22 Dec), as
  with changing the fee. Reply "yes" to keep it, or "all staff".
- Promo codes, "a set number of weeks" on a weekly lesson (rule 4): are they weeks on the calendar, or lessons
  taken? Example: a 4-week code on a weekly lesson from Mon 4 Jan, and the coach is on holiday on 11 Jan. By
  weeks, the lessons of 4, 18 and 25 Jan get the discount (3 lessons). By lessons, 1 Feb's does too (4 lessons).
  Built as weeks, counted from the first lesson, which is what the rule says. Reply "weeks" or "lessons".
- Promo codes, a HiCoach code limited to lesson days (say "lessons until 31 Jan") that takes money off every
  lesson of a weekly lesson: do February's lessons get the discount? Recommended: no, each lesson is checked
  against the code's days and times on its own day (built that way, 22 Dec). Reply "no" or "yes".
- Promo codes, one request for several lessons: the code comes off one lesson, the earliest that a card pays
  for, as a login uses a code once (rule 13). Built that way, 22 Dec. Reply "yes" to keep it, or "every lesson
  in the request".
- Promo codes, credit that arrives after booking: Marcus books a S$80 lesson with a S$40-off code, then buys a
  package before the lesson. His credit now pays for the lesson in full, so the code takes nothing off (rule 3),
  but his one use of the code is spent and counts towards the code's total limit. At booking, the same case is
  refused ("your credit pays for this in full"). Built that way, 22 Dec. Recommended: give the use back when
  credit ends up paying for the whole lesson, so he can use the code another time. Reply "give it back" or "keep
  it as built".
- Promo codes, a lesson put back on after a free cancellation (staff decide a no-show lesson is charged after
  all, or a student's holiday is taken away): its use counts again, also when the code's total limit was reached
  in the meantime, so a "10 uses" code can reach 11. If the same login used the code on another lesson in the
  meantime, both lessons keep the discount. Built that way, 22 Dec. Reply "yes" to keep it, or "take the code
  off" the lesson that comes back.
- Promo codes, HiCoach's part when a disagreement gives a lesson back: the coach gives back only what the
  student was charged, and keeps what HiCoach paid for its code (built that way, 22 Dec, by rule 12's "HiCoach
  carries its own part"). Example: an S$80 lesson with a 100% HiCoach code that the student wins a no-show
  disagreement about. The student paid nothing, so nothing is given back, and the coach keeps S$76.12 from
  HiCoach. Recommended: take HiCoach's part back from the coach in the same share as the lesson given back.
  Reply "yes" to build that, or "keep" to leave it.
- Answered: S$80 for each use. Promo codes, a limit on what HiCoach pays for one use: there is none (built that way, 22 Dec). HiCoach's
  part grows with the coach's price, and a coach can set a price up to S$1,000 an hour. Example: a coach sets
  S$1,000 an hour, a friend with a new login books 2 hours with a 100% HiCoach code, the lesson ends on its own,
  and HiCoach pays the coach S$1,927 with no student money at all. What limits it today: once for each login,
  the code's total uses, its coaches, sports and lesson days, and the days before Sunday's payout. Recommended:
  a most-HiCoach-pays amount on each code (say S$80), and "Paid to coaches" in the admin panel shown for each
  coach. Until it is built, make percentage codes with a small "most uses", or use an amount off (S$20 off)
  in place of a percentage.
- Promo codes, a lesson cancelled for weather with a HiCoach code: it is charged as a late cancellation is, so
  the coach gets HiCoach's part and the student gets the hour back as credit (built that way, 22 Dec, from
  rules 10 and 11). The lesson later booked on that credit brings the coach nothing more. Reply "yes" to keep
  it, or "no" if HiCoach should pay nothing for a weather cancellation.
- Promo codes, the coach's yearly income statement: HiCoach's part is counted under "Students paid" and "You
  received" (built that way, 22 Dec). On an S$80 lesson with 50% off, the row adds S$78.56 to "Students paid",
  though the student paid S$40. Recommended: its own column, "HiCoach paid". Reply "yes" for the column, or
  "keep".
- Promo codes, a HiCoach code on a weekly lesson after the code is stopped: the weekly lesson keeps its
  discount for as long as the code said ("every lesson" means until the weekly lesson ends), and HiCoach keeps
  paying its part (rule 15: a code still applies if it ends after the booking). Reply "yes" to keep it, or
  "stop" if stopping a code should also end it on weekly lessons already booked.
- Promo codes, HiCoach's part and an unpaid card: HiCoach's part goes into the coach's wallet when the lesson
  ends, also when the student's card for the rest was declined and is still owed (built that way, 22 Dec).
  Reply "yes" to keep it, or "wait" to pay HiCoach's part only once the student has paid.
- Promo codes, "what it cost HiCoach" in the admin panel: the list shows "Paid to coaches", the sum of what
  HiCoach paid coaches for each code (built that way, 22 Dec). On an S$80 lesson with 50% off that is S$38.56,
  not the S$40 the student saved, because HiCoach's fee is smaller on the smaller card payment. Reply "yes" to
  keep it, or say which figure you want.
- Promo codes, the same word as a coach's own code and a HiCoach code: on that coach's page the coach's own code
  is the one used while it runs, so the coach pays for the discount, not HiCoach. Once the coach's code is
  stopped or past its last day, HiCoach's is used. A coach can't take a word HiCoach already has, so this
  happens only when HiCoach makes a code with a word a coach had first. Reply "yes" to keep it, or say which
  code should win.
- Promo codes, rounding a percentage: when a percentage leaves part of a cent, which way does it go? Example:
  33% off S$85.50 is S$28.215. Built so the part of a cent is dropped: S$28.21 comes off and the student pays
  S$57.29. Rounding up would take S$28.22 off. Reply "drop it" or "round up".
- Promo codes, an amount off: a coach can type from S$1 to S$1,000 (built that way, 22 Dec). Reply "yes" to keep
  it, or give the smallest and largest amount.
- Changing the fee in the admin panel (your decision of 21 Dec: the staff who approve payouts can change it, a
  new fee applies only to lessons and packages booked after the change, every change is logged). It was built
  on 22 Dec 2026 with the five recommendations below, each as written. Each can still be changed; reply "yes
  to all", or the number and what you want. The rest of what was built is in `docs/requirements.md`,
  "Changing the fee, built 22 Dec 2026".
  1. Which numbers can change? Today there are four: 3.6%, S$1 for each payment, and for a package S$0.50 plus
     S$0.50 an hour. Recommended: all four, each in its own box.
  2. A weekly lesson booked before the change makes a new lesson every week. Do those later lessons keep the
     old fee for good, or take the new fee? Recommended: lessons made after the change take the new fee, and
     the coach is told about the change beforehand, because otherwise a weekly lesson from before never moves
     to the new fee.
  3. A package that renews itself after the change: Recommended: the renewal is a new purchase at the new fee.
     Credit already bought keeps the fee it was bought with.
  4. The lowest card payment (S$1.04 today) is the smallest amount the fee doesn't swallow. Recommended: it is
     worked out again from the new fee, and so is a package's lowest price.
  5. Are coaches told before a fee change, and how long before? The coach terms may promise notice.
     Recommended: the change is entered with a start day at least 14 days ahead, and every coach gets a notice
     in the app and an email on the day it is entered.
- Promo codes on packages (built 22 Dec; slice 11, piece 15): five money points are built the careful way and
  wait for your word. Each is in `docs/requirements.md`, "Promo codes", "A coach's code on a package". Reply
  "yes" to keep all five, or name the number and the option you want.
  1. A code that leaves a price above S$0 but under the lowest price a package can have. Example: 90% off a
     S$50 10-hour package leaves S$5, and the package fee (3.6% + S$0.50 + S$0.50 an hour) is S$5.68, so the
     coach would owe S$0.68. Options: (a) the code is refused for that package; (b) the code is taken and the
     student pays the lowest price, as a lesson does under S$1.04; (c) the package is given free. Built: (a).
     Nothing is bought, and the student reads "SUMMER would bring this package under S$5.71, the lowest price a
     10-hour package can have, so it can't be used here."
  2. A code that takes the whole price. Options: (a) the package is given with no payment and no fee, and the
     coach earns nothing for it, for "Paid upfront" and for "Paid per lesson"; (b) a 100% code is refused on a
     package. Built: (a), as the spec has it for any code that takes a price to S$0. A coach could give away
     10 hours with one code, so check that this is meant for packages too. The student still needs a saved
     card to get a free package: say if that should go.
  3. A package that renews itself. Options: (a) the code comes off the first purchase only, and a renewal
     costs the package's own price; (b) the code comes off every renewal. Built: (a). With "Renew
     automatically" on, the page says before paying "SUMMER comes off this purchase only, so a renewal costs
     the full price, S$955 today."
  4. When a use of the code counts. Options: (a) when the student presses the button, given back if the
     payment fails or is left unfinished; (b) only once the card has paid. Built: (a), as a lesson counts its
     use when the request is sent (rule 14). A declined card gives the use back at once, and so does
     Airwallex being out of reach when the payment is opened. A payment the bank
     wants to approve keeps the use from the press of the button until its form is finished, so the bank's
     form asks for the price the student pressed even when the coach stopped the code in between. If the
     student never comes back the use is given back 2 days after it was first counted, however often they
     pressed the button, so the last use of a limited code can be held for up to 2 days by someone who never
     pays, and that student can't use the code anywhere else until then. A kept code is refused if the
     coach changed the package's price in between. PayNow,
     built 22 Dec 2026, takes no code: see "The booking and payment sweep" at the top of these questions.
  5. A coach who is removed, and other money given back. Options: (a) the coach gives back what the student
     paid for the unused credit; (b) the coach gives back the unused credit at the package's own price.
     Built: (a), with no change to that code (`Packages::PayBack`): it already works from what the card paid.
     A free package gives nothing back. A bank taking the payment back (`Packages::Chargeback`) works from
     the same stored amounts, also with no change and checked with a test (rule 12).
- Changing the fee, what the five answers left open (built 22 Dec 2026 in the cautious way; each is a money
  question, so reply with the number and what you want, or "yes to all"):
  1. Weekly lessons are put on the calendar 4 weeks ahead, so the weeks already there when a change starts
     keep the old fee. A weekly lesson's first lesson at the new fee is about 4 weeks after the start day.
     The other choice: every lesson that takes place from the start day on takes the new fee, also one
     already on the calendar. Built: the fee of the day the lesson was put on the calendar.
  2. A lesson a student asked for before the change and the coach accepted after it keeps the old fee, and
     so does a package a student started to pay for just before midnight. The other choice: the fee of the
     moment the coach accepts, or the moment the money arrives.
  3. A group class has one fee for every place: the fee of the day the class was made. A student who joins
     after the change pays at the old fee. The other choice: each place takes the fee of the day it was taken.
  4. A package priced under the new fee's lowest price can't be bought, sent as a link or renewed until its
     coach sets a new price, and the coach reads why. HiCoach doesn't change the price and doesn't tell the
     coach in a notice of its own. The other choices: raise the price for the coach, or send that coach a
     notice on the start day.
  5. The lines under a price a coach types ("you receive ...") use the fee in force today, also in the 14
     days before a change. The other choice: show both fees while a change is coming.
  6. The limits: a percentage from 0% to 20%, each amount from S$0 to S$10. All zero is allowed. Give other
     limits if you want them.
  7. A change can be cancelled until one hour before it starts, by the staff who approve payouts, and every
     coach is told. After it starts, the way back is a new change 14 days ahead. The other choice: let staff
     put the old fee back at once.
  8. Who is told: every coach account that isn't switched off, listed or not. The email also goes to a coach
     who stopped reminder emails and has no stop link. A coach who joins after a change was entered is not
     told of it. The other choices: no email to coaches who stopped emails; tell a new coach when they join.
  9. The coach terms and the website. The terms (`website/public/terms.html`) say "less HiCoach's fee" and
     give no figure and no notice period. The website's menu on every page says "3.6% + $1 per payment", and
     its questions section states the fee. Neither was changed: legal text and the website's words are yours.
     Before the first change, decide whether the terms should promise the 14 days, and change the website's
     figures by hand on the start day.
  10. A weekly lesson a student asked for before the change and the coach accepted after it: every lesson it
     makes takes the new fee, the first weeks too, because a weekly request has no lessons until the coach
     accepts. One lesson asked for before the change keeps the old fee (question 2), so the two differ. The
     other choice: the fee of the day the weekly lesson was asked for.
  11. Credit with no purchase and no earlier lesson behind it (for example credit moved over from v1) has no
     fee of its own. On the coach's earnings dashboard an hour of it is valued at the fee of the lesson it is
     used on. No money moves by this: only package credit pays the coach when it is used. The other choice:
     value it at the fee HiCoach started with.
  These eleven, and the smaller money choices beside them, are in `docs/decisions-to-check.md` under
  "Changing the fee" (M70 to M83).
- The points still marked Recommended in open decisions 32, 33 and 34 stand until he changes one.
- Which of the student app's design findings 5 and 6 should be fixed? (docs/reviews/2026-12-20-student-app-design-audit.md:
  two kinds of back control, the notifications list's own header.) The build loop fixed 1 and 2, which broke the
  large-text rule, and 3, which broke "No dead ends". 4 needs no change.
- Should hicoach.app's home page swap its app screens, which are cut from the Screen Specs mockup, for photos of
  the built app? (docs/reviews/2026-12-21-hicoach-app-pages-recheck.md, finding 2.) The mockup's booking screen
  says "session", "Review & confirm" and "1.5h", where the app says "lesson" and "1 h 30 min"; the app can be
  photographed in the browser build with the sample data, and `website/tools/screens.py add` swaps a screen
  without touching the page. Recommended: swap them once the coach app's screens stop changing. Nothing waits on it.
