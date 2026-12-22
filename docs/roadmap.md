# HiCoach v2 roadmap

Written 7 Dec 2026 and updated 12 Dec 2026, after the plan review (`docs/reviews/2026-12-07-plan-review.md`). It maps every
feature in `docs/requirements.md` to the piece of work that builds it, and marks what must be ready
when v2 replaces v1.

This page is a map, not a plan. Each slice still gets its own plan, written after its open questions
are answered. The order of slices 3 to 15 is Claude's recommendation, for Joshua to change.

## The launch line

"Cutover" is the night v2 replaces v1: the old app is switched off, the data is moved to Google Cloud,
and v2 goes out as an update on the same App Store and Google Play listings (spec, Cutover plan).

Decided 7 Dec 2026: everything in the spec is built before cutover, except the items under
"After launch" at the end of this page. Nothing else is deferred.

## Where things stand (13 Dec 2026)

This is the one list of what is left. Checked on 13 Dec 2026 against the code on `main`, GitHub's issues
and the branches not merged yet. Whoever builds, fixes or decides something changes its line here in the
same pull request. The rules themselves stay in `docs/requirements.md`.

| Piece | State | What is left |
| --- | --- | --- |
| Slice 1: foundations, sign-in, Home, Schedule | Built. Forgotten password built 12 Dec, in the app and on hicoach.app; tried on a computer with a mail server that delivers nowhere. When it goes live, everyone signed in to hicoach.app with a password is signed out once and signs in again (Google and Apple accounts stay in): hicoach.app's sign-in now ends when the password changes, and a sign-in from before can't show that it hasn't | A real email through Amazon SES has not been tried |
| Slice 2: coach journeys | Built, with the holiday "send a lesson link" button (16 Dec 2026) | Nothing |
| Slice 3: lesson links and the student's page | Built | Nothing |
| Slice 4: payments | Mostly built | Apple Pay in the iPhone app (built for the web pages and on for the test site, where Joshua held S$40 with it on an iPhone on 22 Dec); Google Pay (built for the web pages, 22 Dec, switched off until it is turned on in Airwallex); a few smaller gaps; tries in Airwallex's test system |
| Slice 5: packages and credits | Mostly built. Credit that arrives after booking is reserved at once for the lessons already booked (built 12 Dec) | PayNow (built 22 Dec for hicoach.app, switched off until it is turned on in Airwallex and tried) (a coach closing their own account is built, 22 Dec, on the server, in the coach app and in the admin panel: clicked through in the browser build on the build machine at 390 wide; not yet tried on the test site or a phone; a student or parent closing theirs is built, 22 Dec, on the cautious side of each of the eleven questions, on the server, in the student app, on hicoach.app and in the admin panel: the page and the admin panel clicked through on the build machine at 390 and 1280 wide, the app by widget tests only) (buying a package from the coach's booking page is built, 22 Dec, on hicoach.app and in the app: clicked through on the build machine at 390 and 1280 with payments off, the app by widget tests only; not yet tried on the test site or a phone) (HiCoach removing a coach, with students' unused package credit paid back, is built 16 Dec on the server and in the admin panel; not yet tried on the test site); turning auto-renew on and off in the app (built 16 Dec, server and screen: "Your packages" from Home's coach card, which says before "Turn on" when that buys the next package now and asks first; not yet tried on the test site) |
| Slice 6: coach set-up | Built | Students see the six coach tags on hicoach.app (slice 11, pieces 2 and 3a); the app's booking screen shows them with slice 11's piece 3b |
| Slice 7: student and parent core | Built (17 Dec 2026; hand-over `docs/handover/2026-12-17-slice-7-handover.md`). Website built; app built, with A5 merged as #437. The student pages' new look on hicoach.app (Joshua, 12 Dec), piece 1 of 7: the four tabs, Home, Lessons, Messages and Account, built 12 Dec and tried on the test site 12 Dec as Lisa at phone and computer width (each tab, a lesson, History, the chat, the Account rows, the keyboard order, signing out; not run: a screen reader); piece 2: a lesson's page and the pages under it (moving, cancelling, a skipped week, weather, a no-show, disagreeing) and the History rows, built 12 Dec and tried on the test site 12 Dec as Lisa at phone and computer width: three booked lessons (band, "Booked" chip, the tiles Message, Move lesson and Cancel lesson, the fact rows, the place opening Google Maps where known, the note "From you"); the cancel page read, not sent ("Nothing is charged. Free to cancel until Sun 13 Dec, 7:30 am."); the move page (times by day, 3 days shown, "Show 23 more days" opening to "Show fewer days"); a move request sent for Sun 13 Dec 9:00 am and taken back ("Your request is taken back. The lesson stays at Mon 14 Dec, 7:30 am."); the skipped week (22 groups, 3 shown, "Show 18 more days", all 160 times still in the form); History in the app's words with "Cancelled" chips; a cancelled lesson opened from History (back link "Lesson history", tiles Message and Disagree); the disagree page read, not sent; the keyboard order (skip link, the 4 tabs, Sign out, the back link, the tiles, the footer, each with a 2px outline); no sideways scroll and no console errors. Not tried there: cancelling for real, weather, a no-show, a weekly request (none listed), a class place, payment alerts and a screen reader. Piece 3: the chat with a coach, built 12 Dec and tried on the test site 12 Dec as Lisa at phone (390) and computer (1280) width: the chat opens from Messages with Daniel's photo and name, the way back and "Report or block"; days are headings ("Yesterday", "Today"); a message sent for real showed at once with the box emptied; a message of 2,001 characters was refused with "Keep a message to 2,000 characters." above the box and the text kept; the menu opened and closed with Escape (nothing was sent from it); Daniel's reply, sent through the coach's API while Lisa's page was open, showed without a reload after 19 seconds (the 20-second check; this session's network does not pass the live connection) and Lisa's own message then read "Seen"; keyboard order skip link, the four tabs, Sign out, back, Report or block, the box, Send, the WhatsApp line, the footer, each with a solid 2px outline; no sideways scroll. Not tried there: sending a report, blocking, a lesson card's Confirm, an empty chat, the live connection in an ordinary browser (already under "Not tried for real yet"), a screen reader. Piece 4: a coach's booking page and its custom time page, built 12 Dec and tried on the test site 12 Dec as Lisa and signed out, at phone (390) and computer (1280) width: Daniel's page opens with his photo, "Book Daniel Reyes", "Tennis · S$80 an hour", his reply time and Message Daniel (in the Ink band for Lisa, in a welcome box with "Sign in to book" when signed out); Length with 1 h picked; the times by day, taken times struck through, "Show 19 more days" opening to "Show fewer days"; Who with Me, Chloe and "A new child"; the Repeat every week switch; the Place, Court booking and Note rows; a request sent for real for Chloe for Sun 13 Dec 10:00 am with a note: Picked showed the time, the money line changed to "S$20 is held on your card, not taken." (45 min came from her credit), and the lesson's page then read "Waiting for Daniel"; on Daniel's side the coach API listed it with Chloe, "9 this year", the note, "Paid with 45 min of credit" and "You earn S$18.28"; Daniel declined it and Lisa's lesson read "Not booked" with "Daniel couldn't take this time."; keyboard order skip link, the tabs, Sign out, back, Message Daniel, the lengths, each with a solid 2px outline; no sideways scroll and no console errors. Not tried there: a custom time and its clash, a group class, "Repeat every week" sent, a refused request, a coach with no free times, Daniel accepting in the app, and a screen reader. Piece 5: the pages the Account tab opens (Your children, the parent link page, Holidays, Google Calendar, the WhatsApp number page), built 12 Dec and tried on the test site 12 Dec as Lisa at phone (390) and computer (1280) width: "Your children" with the Ink band and Chloe's row ("9 this year"); adding a child called "chloe" refused with "You already have a child called Chloe." under the name, the name kept and tied to the message; a child added, then removed after the question "Remove Testchild?" with "Keep it"; Holidays empty ("No holidays set." with what to do) and its add box; Google Calendar opened directly shows Lisa's sample connection with Disconnect (the Account row stays hidden while the feature is off on the test site); keyboard order skip link, the tabs, back, the row, the add form, with a visible focus on each; no sideways scroll and no console errors. Not tried there: setting, changing or removing a holiday (it would cancel sample lessons), "Add another parent" and the parent link page, the WhatsApp number page, the real Google connect, and a screen reader. Piece 6 is split in two so each is one pull request: 6a lesson links and package links; 6b group classes, payment pages and the card page. Piece 6a: a lesson link (one lesson or weekly), its decline question and a package link, built 12 Dec and tried on the test site 12 Dec as Lisa and signed out at phone (390) and computer (1280) width, with a lesson link and a package link Daniel sent through the coach API: the lesson link signed out showed the time as the heading, Daniel, the fact rows, "Accept this lesson?" with "Sign in to accept" and Decline, and the sign-in box; signed in it asked where the lesson should be, said "This lesson uses 45 min of your credit with Daniel. S$20 is held on your card 6 days before the lesson." and showed Accept and Decline; Decline opened "Decline this lesson?" with "Keep it", and declining showed "You declined this lesson" (signed out, the link then reads "This link has closed"); the package link showed its rows and "Sign in to buy" signed out, and the Renew automatically switch and the pay box signed in (not bought; Daniel then withdrew the link); no sideways scroll and no console errors. Not tried there: accepting, buying, a weekly link, a refused card and a screen reader. Piece 6b: a group class's page, the payment page (a lesson, a class place, a month of classes) and "Your card", built 12 Dec and tried on the test site 12 Dec as Lisa and signed out at phone (390) and computer (1280) width, on a class Daniel made through the coach API: the band with the class's name and Daniel, the fact rows, each size's price, the cancel and minimum lines, "Before you join"; signed out, "Sign in to join" with the sign-in box; signed in, "Who is joining?" with "Me, Lisa Moh" as a switch, "Add a child" opening, the card line with Change and "Join the class"; "Your card" with Lisa's card row and "Use a different card"; keyboard order skip link, the tabs, back, the place, the switch, "Add a child", Change, "Join the class", Message Daniel, the footer, each with a solid 2px outline; no sideways scroll and no console errors. Not tried there: the waiting list, a payment page with something to approve, money owed on the card page, and a screen reader. Home and Lessons gave an error for anyone with a place in a class; fixed 12 Dec. After the fix, tried on the test site 12 Dec as Lisa at phone width: joining the class for herself ("Your place is booked", "Daniel has been told.", 1 of 4 taken, the "Booked" chip, "Bring a friend" and "Add to the class"); Home and Lessons then opened and listed the class with a link to it; cancelling the place asked "Cancel your place in this class?" with "Yes, cancel the place" and "Keep the place", then said "The place is cancelled. Daniel has been told." with 0 of 4 taken; no console errors. Piece 7: the sign-in box, signed-out Home and the other tabs signed out, forgotten password, the emailed-code page, the reminder-email page, the chat signed out, not found and slow down, built 12 Dec and tried on the test site 12 Dec, signed out, at phone (390) and computer (1280) width: signed-out Home with the "Your lessons" band and the sign-in box (the test site has no Google or Apple sign-in set up, so the email form opens at once), and Lessons signed out; the forgotten-password page (read, nothing sent); a wrong password for an address with no account: "Email or password is not right." under the box's heading, the email kept, the password empty, and "Sign in" as the green main button; signing in as Lisa from Daniel's booking page, landing back on it; "This link isn't right" with "Go to your lessons", which opened Home; no sideways scroll. Not tried there: Google and Apple sign-in (not set up on the test site), sending a code, the reminder-email page, and a screen reader. Booking in the app built 12 Dec, with the custom time (merged and tried on the test site 12 Dec). The weekly request's page in the app built 12 Dec. Declining a lesson the coach sent built 12 Dec on the server and hicoach.app, and its screen in the app 12 Dec (Accept then opened hicoach.app, and is in the app since 16 Dec; declining tried on the test site in the published app 12 Dec). A group class's page for the app, with cancelling a place and leaving the waiting list, built on the server 12 Dec, and its screen in the app 12 Dec; joining the class and its waiting list built on the server 16 Dec, and in the app 16 Dec (a sheet: who, a new child, the lines and the button; tried in the browser build at phone width against a local server). Buying a package the coach sent, from its link (A7): built on the server 16 Dec (the link's page and buying with the saved card, the same service as hicoach.app; not yet tried on the test site), and its screen in the app 16 Dec: a hicoach.app/p/ link opens it, kept through sign-in, with the "Renew automatically" box and Pay (not yet tried on the test site). The student's chat for the app (A8) built on the server 12 Dec and tried on the test site 12 Dec through the API as Lisa and Daniel: the list, the unread number, sending, Daniel's answer, Seen, report and block refusals, block and unblock. Its screens in the app (the Messages tab and the chat) built 12 Dec and tried on the test site 12 Dec in the published app as Lisa, with Daniel answering through the coach API: the unread number on the Messages tab and on Daniel's row; opening the chat; sending; Daniel's answer arriving without a reload, with "Seen"; "Report or block" opening; blocking and unblocking; the number gone after reading; and "Message" on Home's coach card opening the chat. Not tried there: sending a report, a lesson card's buttons, "Earlier messages", the state with no WhatsApp number, the 20-second fallback, tapping the WhatsApp line, and moving through the screen with a keyboard. Account and children for the app (A9, 1, the server) built 12 Dec: the Account tab's rows and "Your children" with "Add another parent", tried on the test site 12 Dec through the API as Lisa and Daniel: Lisa's Account rows; the children screen with Chloe kept on the list; adding, changing and removing a child, with the Account line reading "Chloe and Ethan M" in between; the three refusals for a name used twice, no name and a year not offered; "Add another parent" giving a link and the same link when asked again; Chloe refused removal; Daniel refused another family's child with "That child isn't on your list."; signed out refused; Daniel's own tab with no child. Not tried there: Tom as a second parent and removing a parent, the 4-parent limit, a switched-off account, a holiday's dates, and the Google Calendar row (it is switched off on the test site). Their screens in the app (A9, 2: the Account tab, "Your children" and changing the WhatsApp number) built 12 Dec and tried in the published app 12 Dec as Lisa: the Account rows, "Your children", adding Ethan and removing him after the question "Remove Ethan?"; not tried there: "Add another parent", saving a changed name, and the number screen beyond opening it. Holidays for the app (A9, 3, the server) built 12 Dec: `/api/v1/student/holidays` with hicoach.app's list, preview, setting, changing and removing, in the same words, tried on the test site 12 Dec through the API as Lisa and Daniel: the Account row "No holidays set."; the screen with Me and Chloe ticked; the preview for Chloe over 14 to 20 Dec listing her three lessons with Daniel as cancelled with nothing charged, when her weekly lesson starts again and "Daniel is told." (not set); a holiday for Chloe on 24 to 27 Dec set, the same holiday sent again refused with "Chloe already has a holiday in those dates.", the removal preview ("Nothing changes for your lessons."), removed, and removed again refused with "That holiday isn't in your schedule."; Daniel's own screen with only "Me"; signed out refused. Not tried there: setting a holiday over booked lessons (it would cancel sample lessons), changing dates, a class place or a credit hold in the dates, and a holiday set by another parent. Its screens in the app (A9, 3: Holidays from the Account row, adding, changing the dates and removing, each with the server's review first) built 12 Dec and tried on the test site 12 Dec in the published app as Lisa, at phone width (390): the Account tab's Holidays row ("No holidays set.") opening the app's own Holidays screen, with nothing opened outside the app; the empty state, "Add a holiday" with the date grid (past days greyed and read as "past", today marked), and "Who is away?" with Me and Chloe ticked; 24 to 27 Dec picked (the first and last day marked, the days between read as "in your holiday"); "See what it changes": the sheet "Holiday, Thu 24 – Sun 27 Dec", "Away: you and Chloe.", "Nothing is booked in those dates. No weekly lessons will be made in them.", "Set holiday" and "Go back"; set: the notice "Your holiday, Thu 24 – Sun 27 Dec, is set." and one card each for Lisa ("You") and Chloe, each with Change dates and Remove holiday, read aloud with the dates and the person; Remove holiday on Lisa's card: the sheet with "Remove holiday" and "Keep the holiday as it is", then only Chloe's card left (hers was then removed through the API, so the test site is back to no holidays). Not tried there: changing dates, a holiday over booked lessons (it would cancel sample lessons), a refusal, large text, and a screen reader. Another time for a skipped week for the app (A9, 4, the server): `/api/v1/student/skipped_weeks/:id` with hicoach.app's screen (the suggestions first, then the coach's free times by day) and asking, in the same words, and `api_path` on the skipped-week card, built 12 Dec and tried on the test site 12 Dec through the API as Daniel and Lisa: Daniel skipped Chloe's Sat 9 Jan weekly lesson through the coach API ("Chloe's Sat 9 Jan lesson is skipped. Lisa Moh is told and can pick another time for that week."); Lisa's Lessons listed the week with "Pick another time by Sat 6 Feb." and its `api_path`; the screen: "Pick another time for Sat 9 Jan", "Chloe, 1 h", the three intro lines (why, how to pick, "The lesson costs S$80, as the weekly lesson does. You can pick until Sat 6 Feb."), up to 12 times, "Suggested" first (the nearest free times on Sat 9 Jan, then 11:00 am on other Saturdays), then Daniel's free times by day; asking with no time refused ("Pick at least one time, and no more than 12."); asking for Mon 21 Dec, 7:00 am with a note: "Daniel has your request. You'll be told when Daniel answers.", nothing to approve, the lesson "Waiting for Daniel"; the same ask again refused with "Another time can't be picked for that week any more."; Daniel saw the request with the note on his Requests and declined it; Lisa's lesson then read "Not booked" with "Daniel couldn't take this time.", and the week was back on her Lessons to pick again; Daniel opening Lisa's week refused (not found); signed out refused. Not tried there: a time within 6 days (a card hold) or paid from credit, the bank's approval, Daniel accepting, a coach who takes one time only, and no free times. The test site keeps Daniel's skipped Sat 9 Jan as sample data. Its screen in the app (A9, 4: the skipped-week card on Lessons opens the app's own screen, with the suggestions first, the coach's free times by day, the note and "Ask Daniel", or "Message Daniel" when there is no free time) built 12 Dec and tried on the test site 12 Dec in the published app as Lisa, at phone width (390), with Daniel answering through the coach API: Lessons listed both skipped weeks (Sat 26 Dec and Sat 9 Jan) with "Pick another time by …"; the 9 Jan card opened the app's own screen: the three intro lines, five "Suggested" times, then Daniel's free times by day; Tue 15 Dec, 5:00 pm was picked (read aloud as "…, chosen") and "Ask Daniel" tapped; the request's lesson page opened: "Daniel hasn't confirmed yet …" and "S$20 is held on your card, not taken.", with "Take back request"; nothing opened outside the app; Daniel saw the request on his Requests and declined it; Lisa's lesson then read "Not booked" with "Daniel couldn't take this time." and no hold line, and the week was open to pick again. Not tried there: the card page opening for a refusal (Lisa has a card; tests cover it), the bank's approval, a coach who takes one time only, no free times, large text, and a screen reader. The student's Google Calendar for the app (A9, 5, the server): `/api/v1/student/calendar` with hicoach.app's page in the same words, connecting with Google's return bringing a student back into the app at the student's own screen (a coach at the coach's), disconnecting, and `api_path` on the Account row, built 12 Dec and tried on the test site 12 Dec through the API as Lisa and Daniel, where connecting is switched off: Lisa's screen with "Google Calendar", the intro line, her sample connection ("Connected to …") with the line about deleting a lesson in Google Calendar, the Apple Calendar line with "Google's page", and Disconnect, shown although connecting is switched off there; opened with `?calendar=connected`, "Google Calendar connected. Your lessons appear in it within a minute."; connecting refused with "Google Calendar can't be connected here yet." (`calendar_off`); Daniel's login on the student screen showed his own connection, Lisa on the coach's calendar was refused, signed out refused. Not tried there: connecting for real and coming back from Google (no Google keys on the test site), disconnecting (it would end Lisa's sample connection), and the lost-access alert. Its screen in the app (A9, 5: the Account tab's Google Calendar row opens the app's own screen, with the connected account and Disconnect, the connect button, or the switched-off lines with "See your lessons"; Google's return opens the phone app at it) built 12 Dec and tried on the test site 12 Dec in the published app as Lisa at phone width (390), where connecting is switched off: the Account tab leaves the Google Calendar row out while connecting is switched off, as the spec says; the screen opened as Google's return opens it (`/my/account/calendar?calendar=connected`): the Ink band with "Google Calendar" and the intro, the green line "Google Calendar connected. Your lessons appear in it within a minute.", the account box "Connected to …" with the line about deleting a lesson in Google Calendar, the Apple Calendar line with "Google's page", and the box "Disconnecting takes your coming lessons out of Google Calendar." with Disconnect; Disconnect opened the sheet "Disconnect Google Calendar?" with the red Disconnect and "Keep it", and "Keep it" closed it and changed nothing (nothing was disconnected); a result the server doesn't send (`?calendar=bogus`) showed no line, and nothing opened outside the app. Not tried there: connecting for real and coming back from Google (no Google keys on the test site), disconnecting, the "off" part (Lisa has a connection), large text and a screen reader. With this, A9 (Account, five pieces) is built and tried. A student's weather report for the app (A10, 1, the server): `/api/v1/student/lessons/:id/weather` with hicoach.app's "Report weather" page in the same words, reporting through `Weather::StudentReport` unchanged, and "Report weather" with its `api_path` on the lesson's screen from 1.5 hours before the lesson until it ends, built 12 Dec and tried on the test site 13 Dec through the app's API as Lisa and Daniel: Lisa booked Chloe a lesson with Daniel that morning from his page and Daniel accepted it; Lisa's lesson then offered "Report weather" (inside the 1.5 hours before it); the report screen, before the start, asked "Ask Daniel to cancel for the weather?", said the lesson is still charged and the whole 1 h comes back as credit, and that Daniel can answer until 11:00 am (1 hour after the end) or it is accepted; no times to pick, the button "Ask to cancel"; sending it gave "Daniel has your weather report. You'll be told when Daniel answers." and the lesson's line "You asked Daniel to cancel for the weather. …"; sending again was refused and changed nothing; Daniel's lesson showed "Lisa asks you to cancel for the weather. …" with "Answer by 11:00 am", and agree and decline; he agreed; agreeing again was refused ("That weather report has already been answered."); Lisa's lesson then said "Cancelled" and "Daniel cancelled this lesson for the weather on Sun 13 Dec. It is charged, and 1 h of credit comes back to book with Daniel again.", with no Report weather button. Not tried there: a report during the lesson (picking when play stopped), Daniel saying no, a report left unanswered, the reminders and Daniel's pop-up, and the charge and credit themselves (covered by tests). Its screen in the app (A10, 1: "Report weather" as one of the lesson's action tiles, opening the app's own screen with the question, the charge and credit lines, the times to pick during the lesson and the server's button, then the lesson's page with the server's notice) built 13 Dec and tried on the test site 13 Dec in the published app as Lisa at phone width (390): Lisa booked Chloe a 9:00 am lesson with Daniel that morning and Daniel accepted it; in the app the lesson showed Message, Move lesson, Report weather and Cancel lesson; Report weather opened the screen: the Ink band with "Ask Daniel to cancel for the weather?", "Today, 9:00 am", Daniel's photo with "Tennis with Daniel" and "Chloe, 1 h", the two lines about the charge, the 1 h of credit and answering by 11:00 am, then "Ask to cancel" and "Back to the lesson"; "Ask to cancel" brought her back to the lesson with the green notice "Daniel has your weather report. You'll be told when Daniel answers." and the line "You asked Daniel to cancel for the weather. …", with no Report weather any more, and nothing opened outside the app; Daniel then said no through the API, and Lisa's lesson stayed Booked with "Daniel said no to the weather report, so the lesson is charged in full." Not tried there: a report during a lesson (picking when play stopped), large text and a screen reader. With this, A10, 1 (weather) is built and tried. "My coach didn't show up" for the app (A10, 2, the server): `/api/v1/student/lessons/:id/no_show` with hicoach.app's no-show page in the same words, reporting through `NoShows::Report` and taking back through `NoShows::TakeBack`, both unchanged, and on the lesson's screen "My coach didn't show up" from 10 minutes into the lesson until it ends and "Daniel is here now" ("Daniel did come" after the end) while Daniel hasn't answered, each with its `api_path`, built 13 Dec and tried on the test site 13 Dec through the app's API as Lisa and Daniel, on Chloe's 9:00 am lesson that morning (paid with 1 h of credit): at 9:11 Lisa's lesson offered "My coach didn't show up"; its screen asked "Daniel didn't show up?", said Daniel can answer until midnight, that the lesson is then cancelled and nothing charged, that if Daniel says it went ahead it is charged in full, and that she can take it back if he is late, with the button "Yes, report it"; reporting gave "Daniel has your report. You'll be told when Daniel answers." and the line "You reported that Daniel didn't show up. …", with "Daniel is here now"; reporting again was refused and changed nothing; "Daniel is here now" gave "Your report is taken back. The lesson goes on as booked." and the report button came back; taking back again was refused; reported again, Daniel's lesson showed "Lisa reported at 9:11 am that you didn't show up. If you agree, the lesson is cancelled and Lisa isn't charged. You get no penalty point.", "Answer by midnight", and agree and decline; he agreed, and Lisa's lesson said "Cancelled" and "This lesson was cancelled because Daniel didn't show up. Nothing is charged." Not tried there: Daniel saying no, a report left unanswered past midnight, "Daniel did come" after the end, Tom reporting, and the credit coming back (covered by tests). Found there and fixed 13 Dec: the cancelled lesson also still said "Daniel said no to the weather report, so the lesson is charged in full." from an earlier weather report Daniel had said no to; a cancelled lesson no longer shows that line. Its screen in the app (A10, 2: "My coach didn't show up" as one of the lesson's action tiles, opening the app's own screen with the question, the intro lines and "Yes, report it", then the lesson's page with the server's notice, the waiting line and "Daniel is here now", which takes the report back at once) built 13 Dec and tried on the test site 13 Dec in the published app as Lisa at phone width (390): Lisa booked Chloe a 10:00 am lesson with Daniel that morning and Daniel accepted it; at 10:11 the lesson in the app showed Message, Report weather and "My coach didn't show up"; "My coach didn't show up" opened the screen: the Ink band with "Daniel didn't show up?", "Today, 10:00 am", Daniel's photo with "Tennis with Daniel" and "Chloe, 1 h", the three lines (Daniel can answer until midnight, then cancelled with nothing charged; charged in full if he says it went ahead; she can take it back if he is late), then "Yes, report it" and "Back to the lesson"; "Yes, report it" brought her back to the lesson with the green notice "Daniel has your report. You'll be told when Daniel answers.", the line "You reported that Daniel didn't show up. …" and the button "Daniel is here now", and Report weather and the no-show button were gone; "Daniel is here now" took it back at once: "Your report is taken back. The lesson goes on as booked.", and Report weather and "My coach didn't show up" came back; nothing opened outside the app. Not tried there: "Daniel did come" after the lesson's end, a refusal, large text and a screen reader. With this, A10, 2 is built and tried. Report (a disagreement) with photos and PDFs for the app (A10, 3, the server): `/api/v1/student/lessons/:id/disagreement` with hicoach.app's Report page and its page for adding files in the same words (the form, or what each side wrote with its files and HiCoach's decision), writing through `Disagreements::Write` and files through `Disagreements::Files`, both unchanged, with the coach API's upload flow (an upload link, files with the words or added after, a 5-minute link to open one), and on the lesson's screen "Report" ("Send your side" when Daniel wrote first) and "Add photos or PDFs", each with its `api_path`, and what was written; built 13 Dec and tried on the test site 13 Dec through the app's API as Lisa and Daniel: Chloe's 10:00 am lesson with Daniel that morning had ended; at 11:01 Lisa's lesson showed "Ended" and the report link "Report", with no disagreement yet; the report screen gave "Report a problem with this lesson", its two lines (Daniel sees it and can answer, HiCoach decides; once, until Tue 15 Dec, 11:00 am), the field "What happened?" (1,000 characters) and "Add photos or PDFs" (up to 5 files, 10 MB each); asking for an upload link answered "Uploads aren't working right now. Try again soon.", as the test site has no file storage yet (see "Things only Joshua can do"); sending words only answered "Sent. Daniel is told, and HiCoach looks into it."; sending again was refused ("it was sent already, or the 48 hours after the lesson are over"); after that Lisa's lesson showed the Disagreement part with "You wrote" and her words, and "Add photos or PDFs" instead of "Report", and Daniel's lesson showed "Lisa wrote" with her words and "Send your side". Not tried there: files (no storage on the test site), Daniel's answer and HiCoach's decision through this path, the 48 hours running out. With this, A10, 3's server is built and tried. A10, 3's screen (`/my/lessons/:id/disagreement`, opened from the lesson's "Report" tile, "Send your side" or "Add photos or PDFs"; the lesson shows what each side wrote with its files, each opening through a fresh 5-minute link; the form with the coach app's file picking reused, each file uploaded as it is picked and named when sent; adding files later; each refusal where it belongs) built 13 Dec and tried on the test site 13 Dec after the merge, in the published app as Lisa at phone width (390): Chloe's 9:00 am lesson (Daniel cancelled it for weather, charged, 1 h credit back) showed the tiles Message and Report; Report opened the screen: the Ink band with "Report a problem with this lesson", "Today, 9:00 am", Daniel's photo with "Tennis with Daniel" and "Chloe, 1 h", the two lines (until Tue 15 Dec, 10:00 am), "What happened?", "Add photos or PDFs" with its line, "Add a photo" and "Add a PDF", then "Send" and "Back to the lesson"; "Send" with nothing typed showed "Say what happened, in up to 1,000 characters." in red under the box; with words typed, "Send" brought her back to the lesson with the green notice "Sent. Daniel is told, and HiCoach looks into it.", the Disagreement box ("Daniel is told and can send their side. Then HiCoach decides.", "You wrote" and her words) and "Add photos or PDFs", and Report was gone; the 10:00 am lesson, reported earlier through the API, showed the same box with her words, and "Add photos or PDFs" opened the screen for adding files; nothing opened outside the app. Not tried there: sending files (no file storage on the test site), Daniel writing first, HiCoach's decision, large text and a screen reader. With this, A10 (three pairs) is built and tried. Piece 7, links that open the app and Android's install referrer: hicoach.app links open the app's own screen (iPhone: every link, through Associated Domains; Android: the paths in the app's manifest), signed out after sign-in, and pages the app doesn't show open in the browser; on Android the coach a Google Play link names opens after a fresh install and sign-in, once; the booking page and the lesson link page offer the app with the two stores, built 13 Dec, not tried on a phone yet. Its web part was tried on the test site on 13 Dec, signed out, at phone (390) and computer (1280) width: at the foot of Daniel's booking page, "The HiCoach app" box with "See your lessons, book and message your coach on your phone.", the buttons App Store and Google Play (the Google Play address names Daniel as the coach) and "On an iPhone, tap the link again once the app is installed, and this page opens in it."; at the foot of a lesson link page Daniel sent through the coach API, the same box with a plain Google Play address and "… and this lesson opens in it."; no sideways scroll and no console errors. Not tried: the app side (links opening the app, the install referrer), which needs a real phone | Nothing left to build. To try on phones (a Codemagic test build, Joshua's): the card and the bank's approval (A5, the card trial) and piece 7 (links that open the app); see the hand-over |
| Slice 8: notifications | Built (13 Dec 2026): all 12 pieces of `docs/superpowers/plans/2026-12-13-slice-8-notifications.md` are merged (#366 to #384). Hand-over: `docs/handover/2026-12-13-slice-8-handover.md` | Built: the phone a sign-in uses; Firebase in the app, asking once; sending, with a "recorded only" stand-in and "Phone notices" in the admin panel; opening a push; words for every notice; chat messages by push; the reminder schedule; the student's lesson reminder and the coach's 8 pm briefing; the alarm when the app is closed; the briefing screen; the Notifications settings screen; no urgent email when the push reached the phone; and the list of notices, with a bell on both Homes. Each piece was tried on the test site as far as it allows. Piece 12, tried 13 Dec 2026: through the API Lisa's request took Daniel's unread number from 62 to 63, his list showed the request on the coach side, his decline showed on Lisa's list on the student side, opening a row lowered the number once, and another side's row got 404; in the browser at 390px the bell shows on both Homes, each list opens with unread dots, and a tapped row opens the right screen. Not tried: a push on a real phone, the alarm, the briefing screen, a push arriving with the app open, VoiceOver and TalkBack. Left: Joshua's steps (the Codemagic test build and Firebase values, the APNs key, the Push and Time Sensitive capabilities on the App ID, the Google Play full-screen declaration, `docs/deploy/staging.md` step 12), then the first try on a phone. Four new questions are under "Questions for Joshua" |
| Slice 9: calendars | Built (13 Dec 2026): pieces 1 to 7b are merged (#387 to #394) and piece 8, the privacy policy's Apple Calendar section, is #395. Joshua decided on 16 Dec 2026 that Claude's review stands in for the lawyer's. Hand-over: `docs/handover/2026-12-14-slice-9-handover.md`. Google built, for coaches and students, on hicoach.app and in the app; never connected to a real Google account (the test site has no Google keys). The plan is `docs/superpowers/plans/2026-12-13-slice-9-calendars.md` (13 Dec 2026), 8 pieces. Piece 1, the iPhone's calendar connection and its busy times (server), merged 13 Dec 2026 (#387) and tried on the test site. Piece 2, what the iPhone's HiCoach calendar holds (server), merged 13 Dec 2026 (#388) and tried on the test site. Piece 3, the words for an iPhone's calendar (server and hicoach.app), merged 13 Dec 2026 (#389) and tried on the test site through the API. Piece 4, the iPhone's calendars reached from the app (no new screen), merged 13 Dec 2026 (#390); its Swift is first compiled by the Codemagic iOS build. Piece 5, Apple Calendar on the coach's calendar screen (app, with Schedule's busy label from the server), merged 13 Dec 2026 (#391); in the browser as before; the iPhone parts not run (no iPhone). Piece 6, Apple Calendar on the student's calendar screen (app), merged 13 Dec 2026 (#392); in the browser as before; the iPhone parts not run (no iPhone). Piece 7a, the card after a first booking, the server's part, merged 13 Dec 2026 (#393). Piece 7b, the card after a first booking in the app, merged 13 Dec 2026 (#394); in the browser as before, with no card for a person who has booked before; a real first booking and the iPhone not run. Piece 8, the privacy policy's Apple Calendar section, reviewed by Claude against the code on 16 Dec 2026 (four gaps fixed: turning it off on hicoach.app, the HiCoach calendar's events sent back for a check and not kept, a student's own busy times shown only to them, and iCloud) | Joshua's merge of #395 (a merge publishes hicoach.app); a Codemagic iPhone test build and a real try of pieces 4 to 7b; a first real try of Google Calendar, after Joshua's step 11 |
| Slice 10: chat | Built for coaches and on hicoach.app. The student's chat for the app (A8): the server built and tried on the test site 12 Dec through the API as Lisa and Daniel (the list, the unread number, sending, Daniel's answer, Seen, report and block refusals, block and unblock); the screens built 12 Dec and tried on the test site 12 Dec in the published app as Lisa, with Daniel answering through the coach API: the unread number on the Messages tab and on Daniel's row; opening the chat; sending; Daniel's answer arriving without a reload, with "Seen"; "Report or block" opening; blocking and unblocking; the number gone after reading; and "Message" on Home's coach card opening the chat. Not tried there: sending a report, a lesson card's buttons, "Earlier messages", the state with no WhatsApp number, the 20-second fallback, tapping the WhatsApp line, and moving through the screen with a keyboard | Nothing |
| Slice 11: find a coach | Pieces 1 to 15 built. Piece 15 (22 Dec): a coach's code on a package, on hicoach.app's package page and the app's package screen; it was the rest of piece 14, and its open money points are under "Questions for Joshua". Piece 12 (22 Dec): a coach's own codes through the coach API, `/api/v1/coach/promo_codes`, and the coach app's Promo codes screen. Piece 13 (22 Dec): a coach's own code and HiCoach's own code on a lesson booked at hicoach.app, with HiCoach's part of the price paid into the coach's wallet. Piece 11 (22 Dec): promo codes' records, the rule that says whether a typed code can be used, and HiCoach's own codes in the admin panel; Piece 14, the app's part (22 Dec): the code field on the student app's booking screen, tried on the build machine in a browser at 390 wide | The plan is `docs/superpowers/plans/2026-12-14-slice-11-find-a-coach.md` (#397). Pieces 1 to 8 are merged (#398 to #419) and each was tried on the test site: piece 1, who is listed and in what order (#398); piece 2, the Find a coach page at hicoach.app/explore (#399); piece 3a, the coach's video, badge and tags on the booking page and in the booking API (#401); piece 3b, the same on the app's booking screen (#402); piece 4, writing a review on hicoach.app and the coach's notice (#403); piece 5a, the rating and reviews on hicoach.app's cards, booking page and reviews page, the coach's report and the server's hiding (#404); piece 5b, the admin panel's reported reviews and every review on the coach's admin page (#405; the admin panel itself not driven, as its sign-in is Google only); piece 6a, rating a coach and reading their reviews in the app (#406); piece 6b, the coach's Reviews screen with Report and the new-review switch (#407); piece 7, favourites on the server and hicoach.app (#408); piece 8, the app's Find a coach screen with its favourites, Home's "Find a coach" for someone with no coach and the booking screen's heart (#419; tried as Lisa in the browser build, the Home card for someone with no coach only by tests). piece 9, group classes in Find a coach on hicoach.app and in the app, merged 20 Dec (#465; tests only, not tried on the test site); piece 10's second half, what the coach is told while hidden for points and under "Where your trips start", merged 20 Dec (#466, tests only); banners, its first half, merged 20 Dec (#467, tests only). Piece 11, promo codes' records and HiCoach's codes in the admin panel (`PromoCode`, `PromoCodeUse`, `PromoCodes`, `PromoCodes::Find`, `/admin/promo_codes`), built 22 Dec: tests, and the page clicked through on the build machine at 1280 and 390 wide with Google's sign-in stood in for (a code refused, saved and stopped); not tried on the test site, whose admin panel signs in with Google only. Piece 12's server part, a coach's own codes through the coach API, built 22 Dec: tests only. Piece 13's first part, a coach's own code typed on the booking page of hicoach.app, built 22 Dec (`PromoCodes::Uses`, `Requests::Book`, `Lessons::Payment`): tests, and the booking page clicked through on the build machine; not tried on the test site or in Airwallex's test system, which need a deploy. Piece 12's screen in the coach app, built 22 Dec (#536): tests, and run in Chrome on the build machine at 390 wide against a local backend; not on a real phone. Piece 13's second part, HiCoach's own code on a lesson, built 22 Dec (`PromoCodes::HicoachPays`, `Lessons::Payment#hicoach_pays_cents`, a `promo_code` row in the coach's wallet, "Paid to coaches" in `/admin/promo_codes`): tests, and the admin page read on the build machine; not tried on the test site or in Airwallex's test system, which need a deploy, and that try must happen before go-live. Piece 15, a coach's code on a package, built 22 Dec (`Packages::Quote`, `Packages::Buy`, `PackageLinks::Page`, the student API's package link and the app's package screen): tests, and hicoach.app's package page clicked through on the build machine at 390 and 1280 wide with payments off; not tried on the test site, in Airwallex's test system or on a phone ("Not tried for real yet") |
| Slice 12: coach insights | Built | One question for Joshua (student no-shows) |
| Slice 13: admin panel | Mostly built | Changing the fee is built (22 Dec; the five answers it waited on were built as recommended and can still be changed, "Questions for Joshua"). HiCoach's promo codes with each code's uses and what HiCoach has paid coaches for it (22 Dec), banners (20 Dec), removing a coach (16 Dec) and the oldest app version allowed ("App versions", 22 Dec) are built |
| Slice 14: group classes | Built | Monthly subscriptions were taken out on 16 Dec; their tables stay until Joshua says |
| Slice 15: the move from v1 | Findings written from v1's code (`docs/migration/v1-findings.md`, 12 Dec). The import is planned in 13 pieces (`docs/superpowers/plans/2026-12-12-v1-import.md`) and piece 1 is built (12 Dec): the command with its dry run and counts-only report, the read-only connection to a copy of v1, the lock that stops anything reaching a person or moving money, and logins (email and password). Piece 2's first part is built too (12 Dec): a moved person signs in with Google or Apple, and where the email differs they confirm once with a code sent to the account's email, in the app and on hicoach.app. Piece 2's second part is built too (12 Dec): an account can be switched off. It then can't sign in any way, is signed out everywhere, and can't book or be booked; staff switch it off and on again in the admin panel; the import brings v1's switched-off accounts in switched off. No holds or charges for a switched-off account is built too (12 Dec): switching off cancels what the account has booked, free, and its card is never held or charged while it is off. Staff who approve payouts can have HiCoach pay the coach meanwhile for what was taught and not charged (12 Dec). Tried on a made-up v1 and made-up people only. The rehearsal copy of v1 is agreed (Joshua, 12 Dec): `docs/migration/rehearsal-copy-plan.md`. Its Google Cloud set-up was run by Joshua on 12 Dec and finished; the AWS steps and loading a copy have not been run (`docs/migration/rehearsal-aws-steps.md`, `docs/deploy/rehearsal.md`). Replacing every email address and phone number on the rehearsal site is built (12 Dec): the import does it in the same step that writes the rows, and refuses anywhere else. Tried on made-up people only, not run on Google Cloud. Piece 3 is built (21 Dec): coaches become coach profiles with Tennis at their rate, their weekly hours in Singapore time, their gap between lessons as travel time and their blocked dates as holidays; tried on a made-up v1 only. Piece 4 is built (21 Dec): students become learners with their WhatsApp number, and each coach's Students list has everyone they met in v1. Piece 5 is built (21 Dec): credit balances to the minute and packages on sale. Piece 6 is built (21 Dec): weekly lessons, with the ones a person must check set aside. Piece 7 is built (21 Dec): upcoming lessons, with the credit check. Piece 8 is built (21 Dec): past lessons, cancellations and penalty points. Piece 9 is built (21 Dec): chat text between one coach and one student. Piece 12 is built (21 Dec): the command that books the moved weekly lessons 4 weeks ahead, telling nobody | closed accounts (with closing an account) and pieces 10 and 11 of the import (files, which need v1's storage; cards, which need Airwallex's returned list), the cutover night (its written order is `docs/deploy/cutover.md`). The import, the fill forward and the check ran on a real copy of v1 on 21 and 22 Dec and every number passed. For the rehearsal copy: the limited AWS login is made and its two values are stored, and a second copy of v1 was loaded on 17 Dec with the key made inactive again (`docs/deploy/joshua-steps.md`, step 0), the import is run with `bash rehearsal.sh import` (built 21 Dec, run for real 21 and 22 Dec; `docs/deploy/rehearsal.md`, "Running the import"), and one piece is not built (new code on the rehearsal site from GitHub) |

### To fix

Found in testing on 9 and 10 Dec 2026, and still open on GitHub. Issue
[#266](https://github.com/HiCoach-Pte-Ltd/HiCoach-v2/issues/266) is the whole list.

| Issue | What is wrong | State on 12 Dec |
| --- | --- | --- |
| [#255](https://github.com/HiCoach-Pte-Ltd/HiCoach-v2/issues/255) | New message: tapping a search result does nothing | **Not reproduced, 12 Dec.** A found person opened their chat every way it was tried away from the test site: on a computer-size and a phone-size screen, with the screen-reader mode on, with and without a chat already there. A test now covers it. Try it once on the test site; if it still fails there, the cause is in the test site's own data |
| [#257](https://github.com/HiCoach-Pte-Ltd/HiCoach-v2/issues/257) | The wallet says "Cancelled lesson, James Wong" without saying why money was earned | Fixed 12 Dec: "Late cancellation charge, James Wong", or "Weather cancellation, James Wong" |
| [#253](https://github.com/HiCoach-Pte-Ltd/HiCoach-v2/issues/253) | The sample coach's photo address leads nowhere | Fixed 12 Dec: the sample photos are files on hicoach.app, the test site's old addresses are mended at its next deploy, and the app in a browser can show a photo kept on another site |
| [#263](https://github.com/HiCoach-Pte-Ltd/HiCoach-v2/issues/263) | Eight small things | Five fixed 12 Dec: "Done" on Invite stays on one line; a wrong bank account number is told once; Settings names the saved bank account; a student's card shows the next lesson; Invite's error goes when the coach types. One is as Joshua decided on 9 Dec (the crowns go gold, silver, bronze by row even in a tie). One could not be reproduced (New package kept no price when reopened). One is a question for Joshua (below): which menu item is lit while New lesson is open |
| [#264](https://github.com/HiCoach-Pte-Ltd/HiCoach-v2/issues/264) | A rude "Previous:" note on a lesson card | Fixed 12 Dec: the line now reads "Your previous note: …", so it says whose note it is. The rude words were typed on the test site as a coach's private note; they are not in the sample data, and only that coach sees them |
| [#260](https://github.com/HiCoach-Pte-Ltd/HiCoach-v2/issues/260) | The "New lesson" button covers the end of a list on a phone | Checked 12 Dec at 390 wide: Home and Schedule both scroll clear of the button (the room was added on 8 Dec). Nothing to change |
| [#252](https://github.com/HiCoach-Pte-Ltd/HiCoach-v2/issues/252) | Photo and video uploads fail | Works on the test site since 16 Dec 2026: Joshua made the file storage (staging.md, step 5), and a photo sent as Daniel through the API was stored, shown and deleted. Try once in the coach app, then close |
| [#265](https://github.com/HiCoach-Pte-Ltd/HiCoach-v2/issues/265) | The test site was behind, and its links show Google's long address | The test site is up to date. The long address is only the test site's; the real one is to use hicoach.app |
| [#247](https://github.com/HiCoach-Pte-Ltd/HiCoach-v2/issues/247) | A coach could withdraw with no bank account | The server refuses it while payments are on. Try once more on the test site, then close |
| [#249](https://github.com/HiCoach-Pte-Ltd/HiCoach-v2/issues/249) | Home offered "Withdraw" with nothing to withdraw | Fixed in pull request #279. Look once on the test site, then close |

Smaller, found while building:

- Fixed 22 Dec: three ways a package payment could take the wrong money, each proved by the reviewers of the
  promo code work by running code (spec, "A package payment is taken once"; `docs/decisions-to-check.md`, M56
  to M59).
  1. Two tabs could charge twice. With the bank's form approved in one tab and Pay pressed in another, the
     first payment was taken and then marked as given up, and S$915 was charged again. Now a try is given up
     only after Airwallex has been asked about it and has cancelled its payment, under the coach's lock; a
     payment that turns out held or taken is the purchase, and the other tab shows the package as bought.
  2. A payment whose answer was lost was taken again on the next press: two payments, one credit. Now the
     next press first asks Airwallex what became of the earlier one and records it as the purchase. When
     Airwallex can't be asked, the press is refused with "Your card couldn't be checked right now. Try again
     in a minute." and nothing is charged.
  3. A page left open charged the package's new price, not the price on its button. Now the page and the app
     send the amount the button showed, and a press whose price has changed is refused with "The price
     changed. Check the new price and try again." and shows the new price. An older app build sends no
     amount and is charged the price as it is at the press, as before.
- Found 22 Dec while fixing the three above, and not changed:
  1. Confirming a lesson link holds the card's part as it is at the press, and the page doesn't send the
     amount it showed. The link's own price can't change once sent, but the card's part can: credit used by
     another booking between the page being opened and the press makes the hold bigger than the page said.
     It is a hold, the lesson's page then shows it, and the same check as for a package would close it.
     Fixed 22 Dec (#579): the page sends the amount it showed, and a different one is refused and shown again.
  2. A month of a weekly class marks a failed payment as failed before it lets the hold go, and carries on
     when Airwallex doesn't answer (`GroupClasses::PayMonth`). Money that turns up later is sent back, so
     nothing is kept, but the card can be taken and refunded where a package now waits. No new month is
     started any more; this code only finishes the monthly payments that were under way when they ended.
  3. The stand-in for Airwallex that the tests use cancels a payment whose money was already taken. Airwallex
     refuses that. One lesson test passes only because of it (`test/services/payments/unpaid_test.rb`, "money
     Airwallex's screen took on a card from abroad"). There, money the screen took on a card from abroad is
     logged and the payment is left waiting. On the real system, opening the bank's form again for that
     lesson would be refused with "try again in a minute" each time, because the waiting payment can't be
     cancelled. Nothing is charged twice, but how the student then pays was not traced, and the stand-in
     should refuse what Airwallex refuses so tests show it.
     The stand-in now refuses it (#557). How the student then pays still waits.
- The student pages' design audit (`docs/reviews/2026-12-09-student-pages-design-audit.md`): Joshua picked
  6 of its 23 findings and they are fixed. The other 17 wait for him to pick; some may have been fixed
  since by other work.
- Fixed 16 Dec: the loading circle on the coach's screens is too pale to see easily (2.12 to 1, where 3 to 1
  is the minimum); the coach's screens now use the student's darker Emerald 700 (the theme's default too).
- On the booking page, a "Court or meeting point" typed without a place is dropped without a word (found
  on the test site, 12 Dec). The box should only take text once a place is given, or say that it needs one.
  Fixed 16 Dec: the server refuses it with "Add the place first, then the court or meeting point." and the page and the app keep what was typed.
- In the coach's request pop-up a lesson's length reads "1 hr 15 min" and its credit "1 h 15 min" on the
  next line (found on the test site, 12 Dec). One of the two should change; for the coach screens' audit.
  Fixed 21 Dec: the coach app writes a lesson's length as the credit is written, "1 h 15 min" (Claude's choice).
- A student whose browser note has run out, and who comes back from Google's page in a browser where they
  aren't signed in to hicoach.app, still lands on the coach app's calendar screen. Rare: Google's page left
  open over 15 minutes, then finished in another browser. Found 12 Dec.
  Fixed 21 Dec: a student's note to Google starts with "student." outside its signature, so with no sign-in it
  still leads back to their Google Calendar page on hicoach.app, saying the link ran out.
- On the test site the front address `/` says the page doesn't exist, because the website that sits there in
  real life isn't part of the test site. The sign-in code page and the forgotten password pages fall back to
  it when opened with nowhere to return to. Found 12 Dec.
  Fixed 21 Dec: with nowhere to return to, the sign-in pages, the sign-in code and forgotten password pages, the
  WhatsApp number step and a package's renewal page go to the student's Home (`/home`), on the test site and on
  hicoach.app alike (Recommended: Claude's choice, 21 Dec 2026, in `docs/requirements.md`).
- Fixed 16 Dec: on the app's booking times, a screen reader said the last day twice ('Sat 9 Jan Sat 9 Jan')
  when the last row held one day; a one-day strip now has no week label of its own.
- Fixed 16 Dec: a lesson cancelled late whose credit the coach later gave back now reads "It was a late cancellation, so the
  lesson is charged. Daniel gave back 30 min of credit." (also for a coach-set holiday); the coach's own page already says it in its Waived line.
- Fixed 13 Dec: signing out of the student side in the browser made one `GET /api/v1/student/account` with the
  old sign-in, which answered 401 (seen on the test site, 13 Dec 2026); nothing showed to the person. The
  Account tab read itself again whenever the WhatsApp number it watched changed, and signing out changed it
  to none. It now reads again only for a new number while signed in; a test signs out from Account and counts
  the requests.
- A showcase video filmed on an iPhone is often HEVC (H.265), which Chrome on Android and on Windows may not
  play: the booking page then says "This video didn't load. Reload the page to try again.", which won't help.
  Found 14 Dec (slice 11, piece 3a). Not yet tried with a real iPhone file. A fix needs the app to send a
  format every browser plays, or the video to be converted after upload (which costs money, so it is
  Joshua's call).
- Fixed 16 Dec: a notice changed its words when the lesson it was about moved; every notice now keeps the words it was sent with (story 3).
- Fixed 16 Dec: the admin panel's page for a lesson has a "Money" card: what is owed, held on the card, charged,
  paid with credit, given back (to the card or as credit) and the coach's earning for it, read from the records
  (`Admin::LessonMoney`). The coach's admin page has an "Earnings" card: the wallet's available and pending
  money and the last 5 earnings (`Coach::Wallet`). Found 16 Dec (story 1).
- Fixed 16 Dec: money for an unpaid lesson could be paid to the coach twice in two rare races. First, the card was
  charged while a renewed package's credit, a disagreement's give-back or staff marking it paid settled the same
  lesson. Each of them and the card charge now read what is owed under its lock: they leave a lesson alone whose
  money is held on the card, and the charge takes nothing for a lesson they settled (it takes only the distance
  charge when credit paid the hour). Second, staff switched an account off and covered a lesson while its charge
  was being taken. The charge now waits for the cover and pays the coach nothing more; that money is HiCoach's.
  The charge that was already at Airwallex still goes through. Found 16 Dec (the card API's review).
- When Airwallex's card screen takes money that HiCoach only meant to hold (a lesson still ahead), HiCoach doesn't
  record it as paid and logs an error for staff. The payment then stays "waiting for the bank" until staff act. A spare
  hold can also stay on a card if Airwallex can't be reached while HiCoach lets it go. What happens to that money
  waits on Joshua (see "Questions for Joshua"). Found 16 Dec (the card API's review).
- Fixed 16 Dec: the admin panel's top bar wraps onto more lines on a phone (390px), the links are 44px tall and
  the page is no longer 1154px wide; the tab strips (Chats, Reviews, Coaches, Students) wrap too. The five pages whose tables
  didn't fit (Coaches 492, Students 649, Response times 517, Sports 498, Staff 549) are fixed too: see below.
- Fixed 16 Dec: on a phone (390px) the tables of the Coaches, Students, Response times, Sports and Staff pages, and the Lessons page's search results (483px), scroll
  sideways inside their own box (a focusable region with a label), so every page in the admin bar is 390px wide.
  The computer view is unchanged.
- Fixed 21 Dec (audit 005, `docs/reviews/2026-12-21-admin-panel-design-audit.md`): on a 1280 screen the admin
  panel's top bar took three lines (216px), with "Staff" alone on the second and the email on the third. Who is
  signed in now sits beside the logo and the links have one line under it (121px). On a phone the Banners page's
  file picker ran 34px past the edge; it now stays inside.
- Fixed 16 Dec: the app's sheet for joining a group class marks who has a place already. `join.who` says it for the login (`myself.in`) and each child (`children[].in`), by the rule joining uses; the sheet shows them ticked, not changeable, with "Has a place", and doesn't send them again. Found 16 Dec (the review of the app's join sheet).
- Fixed 22 Dec, as Joshua answered on 21 Dec: when Tom adds Chloe back for one week of a class Lisa booked, only
  that week is Tom's. Before, Tom became the payer of every later week too. Found 16 Dec (the review of joining a
  class in the app).
- Fixed 14 Dec: the daily job that reads coaches' trip-start positions again (slice 11, piece 1) read them in
  no set order, so one of its tests passed or failed by chance and failed on `main` after piece 2's merge.
  It now reads the place that has waited longest first, which is also the right order when Google stops a
  run partway.
- Fixed 12 Dec: on hicoach.app the word "Sign in" at the top led to a page that said "That page isn't here"
  (Joshua found it). It now opens a Sign in page with the two ways in, Coach and Student or parent, and no
  link on the website points at `/home` any more. Until v2 opens, the student's way in is the test site's
  sign-in, at Google's long address; at launch it becomes hicoach.app/home (`website/README.md`).
- "Find a coach", at the top and the foot of hicoach.app and on its "page isn't here" page, leads to
  `/explore`, which says the page isn't there. Found 12 Dec. The page is built (slice 11, piece 2) and runs on
  the test site, but hicoach.app reaches it only once the backend is live and `firebase.json` gets its rewrites
  (`website/README.md`). Until then the link stays as it is: pointing it at the test site would show real
  visitors made-up coaches (Recommended: Claude's choice, 14 Dec 2026).
- Fixed 12 Dec: a switched-off student's lesson that was already booked could still be held and charged, and
  their package could still renew. Switching off now cancels what the account has booked, free, and no card
  of a switched-off account is held or charged (spec, "Accounts that are switched off").
- Fixed 12 Dec: a student could ask to move a lesson, or ask for another time for a skipped week, with a
  switched-off coach, and a coach could propose a new time to a switched-off student. All three are refused
  now, and switching off closes the requests that were waiting.
- Fixed 12 Dec: a chat connection ticket or a Google Calendar connect note made before an account was
  switched off worked again if staff switched the account on inside its 1 or 15 minutes. Each now carries
  the sign-in it was made in, which switching off ends.
- Fixed 12 Dec: a lesson, request or class place that the switching off missed (a booking going through
  at that very moment) stayed booked unless a card hold fell due for it, and a request lapsed as one the
  coach missed. A check that runs every minute now closes whatever a switched-off account still has, with
  payments on or off, before a request can lapse.
- Fixed 12 Dec: a late cancellation could be dropped for good, never charged and never recorded as unpaid.
  It happened when its hold was gone at Airwallex and Airwallex stopped answering while the card was held
  afresh, or when Airwallex's message about the dropped hold arrived before the charge. It is now taken up
  every 5 minutes until it is charged or recorded as unpaid.
- Fixed 12 Dec: the check "is this account switched off?" before a card is held or charged could answer
  from what the same job had read a moment earlier. It now asks the database every time.
- A weekly lesson, class place or group class of a switched-off account that can't be closed (a record that
  breaks a rule) stays open until a developer mends it. It is in the error log once a minute and on the
  "Account" section, and no card is held or charged for it. A lesson in that state is cancelled all the
  same a day before it starts; these three are not. Found 12 Dec.
- A month of a weekly class that is dropped has its payment let go at Airwallex while the coach's lock is
  held (`GroupClasses::PayMonth.fail!`), so that coach's other bookings wait for Airwallex's answer.
  Switching an account off lets it go after the lock is free; the other five callers don't yet. Found 12 Dec.
- Fixed 22 Dec: a late cancellation whose hold had been let go just before it was cancelled (a hold being
  renewed, for one) was never charged. The saved card is now charged within 5 minutes, or the lesson is
  recorded as unpaid. Found 12 Dec 2026.
- Fixed 22 Dec: the "Not cancelled yet" line on the "Account" section now also counts weekly-class memberships,
  weekly classes, waiting-list places and packages that still renew by themselves, so it no longer disappears
  while one of those is left. Found 12 Dec.
- Fixed 22 Dec: a coach who gave credit back and then lowered the amount read the new, lower amount on the
  lesson, though the credit stayed as it was when a booked lesson had already reserved it. The student was
  told the lower amount too. Amounts below what is already used are no longer offered, and are refused. Found
  12 Dec.
- Fixed 22 Dec: when credit that arrives can't be given to the booked lessons because of a fault, it is
  reported and now tried again, 5 times over a few minutes (`TopUpCreditJob`). Until then those lessons
  showed the card and used the credit only at their end. Found 12 Dec.
- Fixed 22 Dec: someone who pressed a pay or card button too many times in a minute read "Cards can't be added
  right now", also on a page for paying a lesson. It now says "That's a lot at once. Wait a minute, then try again."
- Fixed 23 Dec (#755): a late cancellation that credit paid in full stayed in the list the charging job looks at every
  5 minutes, and each run found nothing to take for it. Found 12 Dec.
- Fixed 22 Dec: a lesson that was taught, whose hold Airwallex dropped and said so (a lesson waiting more than
  about 7 days on a no-show report, or on an account that was switched off), and whose payer had no card left by
  then, was marked completed without being recorded as unpaid. The coach was not paid and nobody was told. It is
  now recorded as unpaid, as a late cancellation in the same spot is. Found 12 Dec 2026.
- When a month of a class is dropped and letting its payment go at Airwallex fails, nothing tries again:
  the hold stays until the bank drops it. Found 12 Dec. Left as it is (22 Dec), with the month payment let go
  under the coach's lock above: no month has been sold since monthly payments were taken out, v2 has never been
  live with them, and `GroupClasses::PayMonth` is to be deleted.
- The database has no limit on how long a request or job waits for a coach's lock (`lock_timeout`), so a
  lock held for long delays the every-minute job that closes what switched-off accounts still have.
  Found 12 Dec. Left as it is (22 Dec): a limit would also stop a payment half way, after the card is charged
  and before HiCoach has written it down, which is worse than a wait.
- Fixed 12 Dec: a lesson whose hold had run out at Airwallex, with Airwallex's message never arriving, could
  never be charged. Every run failed, the lesson stayed confirmed and the coach was never paid. This could
  happen to a lesson that waited on a no-show report, or on an account that was switched off. When the money
  can't be taken from a hold, HiCoach now asks Airwallex whether the hold is still there, and if it is gone
  tries the saved card afresh or records the lesson as unpaid.
- Fixed 12 Dec: one test failed when it ran alone (`test/integration/api/v1/live_test.rb`, "a signal that
  can't be sent doesn't lose the message"). It now makes its chat before the live server is swapped out.
- Fixed 12 Dec: the import's test that no email is sent failed now and then, when a package renewal test
  had run before it in the same process and left its email behind. It now starts with no emails kept.
- Fixed 16 Dec: the student app's tab bar cut its labels with very large text ("Messag", "Accoun" at 200%);
  the labels of both tab bars now stop growing at 120% and stay whole (a Recommended in `docs/requirements.md`, "Student screens in the phone app", waiting for
  Joshua as `docs/brand.md` says not to clamp text).
- Fixed 21 Dec: with a screen reader, a lesson card, a request, a chat, a notice and a list row were two things:
  a button holding the words, and above it a tap with no words. Each is now one button that reads its words and
  opens its page, in both apps (student Home and Lessons, coach Home, Schedule, Messages and Students). A
  student's card on the coach's Students tab is 44 high where a screen reader taps it. `test/app/guidelines_test.dart`
  runs Flutter's own checks (a label on everything tappable, 44 by 44) on those screens.
- Fixed 21 Dec: the same checks now run on 12 more screens (student Find a coach, Your packages, Your children,
  Notifications and a lesson; coach Wallet, Earnings, Stats, Settings, Notifications, Packages and a lesson). Only
  Earnings failed: its month-by-month chart was a wordless button above the months, which are buttons of their own.
  The chart no longer offers itself to screen readers; each month still does.
- Checked 21 Dec: with the server down, all 22 main screens of both apps (student Home, Lessons, Booking,
  Holidays, Account, Messages, Find a coach, Your packages, Your children, Notifications and a lesson; coach Home,
  Schedule, Students, Messages, Wallet, Earnings, Stats, Settings, Notifications, Packages and a lesson) say what
  failed and offer "Try again", and while the server is slow each shows a spinner on top. None needed a fix;
  `test/app/error_states_test.dart` and `test/app/slow_states_test.dart` keep it that way.
- Fixed 20 Dec: "Decline" split at 200% where a coach answers a request, on the lesson and in Schedule's
  Requests (audit finding 1). With large text the two answers go one under another, the one that moves the lesson
  on top (Recommended: Claude's choice, 20 Dec 2026). The 200% word test covers Requests and such a lesson.
- Fixed 20 Dec: words broken in the middle at 200% on the coach's Home, Schedule and Wallet (audit finding 1).
  A lesson card, and a lesson in Schedule's week list, put the time above the lesson instead of beside it;
  Schedule's Day and Week go under its title; a money figure, "Schedule", the weekday names and a day's number
  are drawn smaller to fit rather than split. A test with the app's own fonts fails on any word split across
  two lines on Home, Schedule, Wallet and Messages, on 390 and 320 wide phones.
- Fixed 20 Dec: the same on Earnings, Stats and the Students tab. Rows of figures go one under another; a label
  and its figure (the income statement, the average month, next month, how lessons went) put the figure under the
  label when both don't fit; a student's three buttons go one under another, each icon beside its word. The test
  above covers these three screens too. Still open from finding 1: "Decli / ne" on a lesson.
- Fixed 20 Dec: the coach app's Home and Schedule with very large text. At 200% the Wallet goes under Month to
  date, the Withdraw button under its line, the bell and Invite to a line of their own when the photo leaves them
  no room, a Week legend wraps, and on a small phone (320 by 640) Schedule's header keeps to half the screen and
  scrolls inside it. A test runs both screens at 200% on 390 by 844 and 320 by 640 phones and fails on any
  overflow. (The greeting and the tab bar were fixed before.)
- Fixed 20 Dec: the coach's Messages tab with very large text. At 200% "New message" ran 26px past the edge
  (96px on a 320-wide phone) and a chat's time 29px; now "New message" goes under the title and the time under
  the name. The test above covers Messages too.
- Fixed 20 Dec: a lesson's row of buttons split words ("cancellatio / n" at normal size when a reschedule
  request gave it four buttons; "Messa / ge" at 200%). The row now measures the longest word of its buttons at
  the reader's text size and moves buttons to a second row before a word would break (coach screens audit,
  findings 1 and 3).
- Fixed 20 Dec: Google Calendar settings showed "Calendars that block lesson times" over nothing when the account
  had no calendars of its own; one sentence now says so instead (audit finding 19).
- Fixed 20 Dec: the coach app mixed curly and straight apostrophes ("computer’s" beside "Alex's card" on a
  lesson). All are straight now, and a test keeps them that way (audit finding 23).
- Fixed 20 Dec: the request pop-up at 200% text left less than one request between its title and Snooze. With
  large text the title, the requests and Snooze scroll together, and the bell beside the title goes (audit
  finding 7).
- Fixed 20 Dec: on a computer, Tab on Home zigzagged between the two columns (the lesson card, then the
  leaderboard and chart, then back up to the requests). Each column is now its own Tab group, so Tab finishes
  the left column first (coach screens audit, finding 8). Whether every stop shows its ring is still to check
  in a browser.
- Fixed 20 Dec: the student cards drew Message and Package as filled icons, which the brand rules out, and
  Package showed a send arrow. Both are outlined now, and Package shows the ticket that Settings uses for
  packages (coach screens audit, finding 15).
- Fixed 20 Dec: the student app with very large text (audit 004, `docs/reviews/2026-12-20-student-app-design-audit.md`,
  finding 1). At 200% a lesson card's time read "11:00 / am", and the booking and holiday calendars "Mo / n" and
  "2 / 0". The time goes above the lesson on one line, and a day's name and number, the month and a coach's tag
  are drawn smaller rather than split. A test checks Home, Lessons, booking and Holidays at 390 and 320 wide.
- Fixed 21 Dec: Find a coach at 200% text showed "Anywhere in", the rest of the area's name hidden under one line
  (audit 004, finding 2). The area picked is drawn whole on one line, smaller if need be.
- Fixed 16 Dec: the app's sign-in screen with very large text on a small phone (320 by 640 at 200%) ran off
  the bottom of the screen; the whole screen now scrolls.
- A class that isn't there answers the app with "That lesson isn't in your schedule." The app shows its own
  "Couldn't load this class." instead, so nobody reads it today. Found 12 Dec.
  Fixed 16 Dec: the API now answers "That class isn't in your schedule." for a missing group class.
- A holiday's dates have no limit, so one ending in a far year (9999) makes setting, previewing or changing it
  walk every week and day and can stall the server, on hicoach.app and in the app's API. Found 12 Dec.
  Fixed 22 Dec: a holiday's last day is no more than 1 year after its first (small choice 4 of 21 Dec).
- Fixed 16 Dec: a lesson Tom books for Chloe is held on his own card, so he already got the payer's line; the gap was another time for a
  skipped week, held on Lisa's card. Tom now reads "Lisa's bank wants Lisa to approve the payment for this lesson. Ask Lisa to approve it now, so the
  lesson can go ahead when Daniel accepts.", and the app shows it with no approval page to open.
- Fixed 16 Dec: NUL characters are taken out of everything a page or the app sends, in the web, API and admin base
  controllers (`TextParams`), so no name, note or place holding one is a server error. A note sent as a list or an
  object is no note on booking, moving, cancelling, and the coach's lesson and group class cancelling
  (`TextParams#text_param`) (found 12 Dec). Fixed 16 Dec: the other text fields (a child's name, the coach's lesson title and notes, chat
  texts, reasons, places) are read with `text_param` too, or only when they are text in the services that read a whole
  request, so a list or an object is no text: a child's name sent as `["a"]` adds nobody, and a title or note sent that way changes nothing (found 16 Dec). The reasons for reporting and hiding a review are slice 11's and are left to it.
- Fixed 16 Dec: on the app's screen for moving a lesson, the times now stay shown while they are read again after
  "That time isn't free any more", and the screen scrolls to what was said, as for a skipped week. A refusal said
  above the button (the skipped week's and the report screens') now scrolls inside a limit of 15% of the screen
  instead of growing the footer, so at 200% text on 390x844 and 320x640 the times keep room (found 12 Dec).
- Fixed 16 Dec: before the lesson starts, a weather report Daniel says no to reads "Daniel said no to the weather report, so the lesson goes ahead as
  booked." on hicoach.app, in the app and in the notice; once it has started or ended it still says it is charged in full.
- From the security review of the report server (#361), all there before it, on the coach's side too (found
  13 Dec):
  - A signed upload link for a disagreement file stays usable for its 15 minutes after the file is attached,
    so the file in the bucket could be replaced after it was sent (`backend/app/services/disagreements/files.rb`).
    The fix is ready to make but waits on a bucket change (see "Questions for Joshua", 21 Dec).
  - Fixed 21 Dec: a disagreement file's type was taken from what the bucket was told, not from the file's bytes.
    Before a file is attached its first bytes are read from the bucket and must be a JPEG's, PNG's or PDF's
    (`MediaStore::SIGNATURES`). Since 21 Dec the coach's own photo and video (`Coach::Media`) are checked the same way:
    a JPEG, PNG or HEIC photo, an MP4 or MOV video.
  - Fixed 21 Dec: upload links that are asked for and never sent had no limit per lesson (they are deleted after a
    day). One person may now have 10 waiting on one lesson, twice the 5 files a side can send (Claude's choice).
- Fixed 16 Dec (from the review of #362, found 13 Dec): in the app, a report sent again after one whose answer was
  lost (a disagreement, a weather report or a no-show) now shows the lesson, as the API's README says, with the
  API's sentence in a note; adding files again after a lost answer shows the lesson when the files are already on
  what was sent (without "The upload didn't arrive"), and a file refusal under the files only when one did not arrive. The coach's own report sheet is
  separate code and is unchanged.
- Fixed 16 Dec: `Coach::BookingPage::RESERVED` now lists hicoach.app's own pages, and a test keeps it in step with the
  website, the server's routes and the app's list (from the review of #364, found 13 Dec). The address
  a new coach is given from their name (`CoachProfile#generate_slug`) is now also a usable one (3 to 30 characters,
  not a site word: "Home" gets "home-2", "Al" gets "al-2"), and a name with no Latin letters gets "coach-2"; the
  coach's own "change my address" check (`Coach::BookingPage.usable?`) is the same rule. Existing addresses are not
  changed. The v1 import writes with `insert_all` and must make its addresses by
  the same rules (found 16 Dec).
- From the review of #368 (found 13 Dec): a push is not checked again when its job runs, so a booking request
  already answered, or a hold already fixed, is still pushed if the job runs late. Jobs normally run within
  seconds.
- From the review of #368 (found 13 Dec): a fault other than a busy Firebase while sending one push (for
  example a notice missing a word's data) leaves no row in the push log; it shows only as a failed job.
  Fixed 21 Dec: such a fault leaves a "failed" row naming it (shown on the admin panel's Phone notices), and the job
  still fails. Chat and reminder pushes are unchanged.
- Fixed 16 Dec (from the review of #376): the package pushes now open the app's package screens, not the urgent email's web link.
  A renewal declined, one that needs the bank's approval, and a renewal stopped for a new price or a missing card open the
  package link's screen (`/my/package-links/<code>`), where the server's line and its hicoach.app button for the card or the bank
  are; renewing soon, renewed and credit extended open "Your packages". The email keeps its link. An older app opens Home.
- Fixed 12 Dec: one app test failed now and then when the whole suite ran
  (`mobile/test/features/lesson/disagreement_files_test.dart`, "a photo goes as a JPEG"). It stopped waiting
  once the photo's upload was asked for, but the photo's row appears only after the upload finishes, and it
  gave up after 5 seconds. It now waits for the row itself, for up to 20 seconds. The failure could not be
  made to happen here, even with every processor kept busy, so the fix rests on reading the code.
- Fixed 12 Dec: a package renewal test failed about one run in five, because it ordered two records by a
  time that was the same for both.
- Fixed 12 Dec: some tests failed once the real date passed the sample time of 12 Dec 2026, 8:45 am, which turned GitHub's Tests check red on main. They now set their own time, and the whole suite was run with the clock moved back and forward.

### To build: changes already decided

| What | Where it is decided | State |
| --- | --- | --- |
| Take monthly payments out of group classes: paid per class only | Spec, Group classes, "Paying" | Built 16 Dec (tests; hicoach.app's class page seen on the build machine at phone width, the coach app's class form on 22 Dec). Nobody can start paying monthly: the choice, the "Or monthly" price and "If you pay for each class" are gone from hicoach.app, a choice sent anyway is refused, and the coach's form has no monthly price. A student who had paid a month keeps it to its end, is charged no new month, then keeps the place and pays for each class (Claude's choice, for Joshua to confirm; nobody is sent a notice about it). Still to do, with Joshua's say: delete the monthly tables, columns and the code that runs the paid months out, once no paid month has a class left |
| The rain forecast on lesson cards comes from NEA, not OpenWeather (Joshua, 12 Dec 2026: "The OpenWeather forecast is very inaccurate, so I think for the forecast, let's just use NEA's forecast") | Spec, "Weather on the lesson card", top of the section | Built 12 Dec and tried on the test site the same day, in the published app as Daniel: the card for Sun 13 Dec 7:00 am read "No rain forecast" (it read "23%" before), the credit read "Weather data: NEA" and its sheet opened. Not seen there yet: a card on a day NEA forecasts rain. NEA's own page could not be read from the build machine, so the words were not compared with it. The server reads NEA's 2-hour forecast every 15 minutes and its 24-hour forecast every 30 minutes again, and lesson and class cards say NEA's words when they mean rain ("Thundery showers · no rain as of 3:55 pm") or "No rain forecast"; the lesson's page says "NEA's forecast: thundery showers". The API's `chance` became `forecast`. OpenWeather's code, its table, its key in the deploy, its credit and its logo are gone, and the credit line reads "Weather data: NEA". The two forecast feeds were read from their shape in the code of 9 Dec 2026, since this session couldn't reach data.gov.sg |
| The group class waiting list offers "Join automatically" or "Tell me when there's a place" | Spec, Group classes, "The waiting list: two choices" | Built 16 Dec on hicoach.app's class page, in the app's API (`wait` with `way`, `wait_way`) and in the app's join sheet: the two ways, automatic joining until 3 hours before, everyone told after that, changing way, and a list for each week of a weekly class. Tried 16 Dec on this machine at 390px, on the class page and in the app in a browser (each way joined, changed, a place told of and taken; not run: a real phone, a real push or email, a screen reader). For Joshua: "Tell me" needs a saved card too, and the coach's screen doesn't say which way each student picked (spec, "Built 16 Dec 2026" under the two choices) |
| A student books by length (30 min to 2 h), and can ask for a custom time | Spec, "The length of a booked lesson" and "A custom time" | Booking by length built 12 Dec on the server and hicoach.app's booking page: starts on the hour and the half hour, a lesson beside another keeps its length after the travel time (the shortened "45 min" times and their lower price are gone), the simpler layout. Moving a lesson and another time for a skipped week start on the half hour too. The custom time built 12 Dec on the server and hicoach.app (its own page, at once saying whether the coach is free, one lesson, outside the weekly hours allowed), with "Outside your weekly hours" on the coach's request and the coach app's "Custom times" switch. The booking page's details step built 12 Dec: "Place", "Court booking" and "Note" as three rows that open, and one line about the money that the server works out from what the booking would hold. The booking API for the app built 12 Dec (`/api/v1/student/coaches/:slug/booking`: the screen, the custom time, the details step with the weekly question, the place's charge, and sending, where the same request sent twice books and holds once). The app's booking screens built 12 Dec, the custom time's among them, and the weekly request's own page in the app |
| A student declines a lesson the coach sends | Spec, "A lesson the coach sends" | Built 12 Dec on the server and hicoach.app, then in the app: a "Waiting for you" card opens the lesson's screen, with "Accept this lesson?", Accept and Decline, which asks first. Accepting in the app's API is built on the server, 16 Dec (`POST /api/v1/student/lesson_links/:code/accept` and `/place`, the same services as hicoach.app, with the card and the bank's approval handed to hicoach.app). Accepting is in the app (#414, #425); its screen, built 16 Dec: what Accept asks for (a new child's name and birth year, the place picked from search or typed) in the amber box, the notice, the card and owed-lesson lines with their button, and refusals at the top. The card and the bank's approval open the app's own "Your card" and "Approve your payment" (A5, 17 Dec) |
| Packages that renew by themselves | Spec, Lesson packages, "Auto-renew" | Built on the server, hicoach.app and the app: the box when buying, turning it off, the renewal itself, "Your packages" with auto-renew on or off (#427, #431) and buying with the box (#444, #447) |
| A coach books a lesson as already confirmed, paid with the student's credit | Spec, "Lessons the coach confirms" | One lesson built 16 Dec, on the server and in the coach app's New lesson ("Book as confirmed", which asks first): credits only, at least 24 hours ahead, no distance charge, the student told at once and free to cancel for 24 hours. Tried 16 Dec on the build machine in a browser at 390px (not run: a real phone, a real push, a screen reader). A weekly lesson built 16 Dec the same way: the credit pays while it lasts, then the saved card under the usual hold rules, and with no saved card each of those weeks goes out as a lesson link and the coach is told. Its screens tried 16 Dec in a browser at 390px (not run: a real phone, a real push, a screen reader, a real card). Claude's choices for Joshua are in the spec under "Built 16 Dec 2026" and "Weekly, built 16 Dec 2026" |
| Requests for the same time shown as a stack of cards | Spec, "Booking a lesson" (Joshua, 11 Dec 2026) | Built on 11 Dec and brought onto `main` on 16 Dec in the pull request from `claude/same-time-request-stack`, waiting for review |
| The cancel sheet's weather line says only what reaches the payer | Spec, Cancelling, "The cancel sheet's weather line" | Built 12 Dec |
| The coach's weather button: "Weather cancellation" or "Weather stop" | Decided by Joshua, 12 Dec | Built 12 Dec: "Weather cancellation" before the lesson starts, "Weather stop" once it is under way |
| The student pages on hicoach.app look like the student side of the app | Joshua, 12 Dec; `docs/brand.md`, "Design rules" | Piece 1 built 12 Dec: the four tabs, Home, Lessons, Messages and Account. Piece 2 built 12 Dec and tried on the test site 12 Dec: a lesson's page, moving and cancelling, a skipped week, the weekly request's page and the History rows. Piece 3 built 12 Dec and tried on the test site 12 Dec: the chat with a coach. Piece 4 built 12 Dec and tried on the test site 12 Dec: a coach's booking page and its custom time page. Piece 5 built 12 Dec and tried on the test site 12 Dec as Lisa at phone (390) and computer (1280) width: Your children, the parent link page, Holidays, Google Calendar and the WhatsApp number page (not tried there: setting, changing or removing a holiday, "Add another parent" and the parent link page, the WhatsApp number page, the real Google connect, and a screen reader). Piece 6 is split in two so each is one pull request. Piece 6a built 12 Dec and tried on the test site 12 Dec: a lesson link (one lesson or weekly), its decline question and a package link. Piece 6b built 12 Dec and tried on the test site 12 Dec: a group class's page, the payment page and "Your card" (joining and cancelling a place tried there too). Piece 7 built 12 Dec and tried on the test site 12 Dec, signed out, at phone (390) and computer (1280) width (signed-out Home and Lessons, the forgotten-password page, a wrong password, signing in as Lisa from Daniel's booking page and landing back on it, "This link isn't right", no sideways scroll; not tried there: Google and Apple sign-in, which the test site hasn't set up, sending a code, the reminder-email page, and a screen reader): the sign-in box (Google, Apple and the email row one under the other, Sign in as the one main button, a wrong password keeping the email typed), signed-out Home in the tall Ink band of the drawing's Welcome, and the other signed-out tabs, forgotten password, the emailed-code page, the reminder-email page, the chat signed out, not found and slow down, each with its name in the Ink band and its content in boxes. Nothing is left to build in the look |

### To build: the rest, by slice

- **Slice 2:** nothing left. The button after a coach removes or changes a holiday ("Send Marcus a lesson
  link" under each lesson that stays cancelled) was built 16 Dec 2026.
- **Slice 4:** Apple Pay on the web pages was built 22 Dec 2026, is on for the test site, and waits for a try on an iPhone
  (`docs/deploy/staging.md`, step 13). Still to build: Apple Pay in the iPhone app, once the web pages have shown
  that its holds work, and Google Pay. A student disputing a package payment with their bank was built 22 Dec 2026 (branch
  `claude/package-chargebacks`; its money questions are in "Questions for Joshua"); the "Evidence" page for a
  disputed package was built 22 Dec 2026 (branch `claude/package-dispute-evidence`). A disputed lesson's
  evidence on one page for staff was built 20 Dec 2026, for a lesson and for a group class place.
- **Slice 5:** PayNow at the package checkout: built 22 Dec 2026 for hicoach.app and switched off until it has been
  tried in Airwallex's test system. A coach closing their own account: built 22 Dec 2026
  (`docs/requirements.md`, "A coach who leaves"; HiCoach removing a coach, with students' unused package credit
  paid back, is built, 16 Dec). A student or parent closing their account: built 22 Dec 2026 on the cautious
  side of each question below (`docs/requirements.md`, "A student or parent who leaves"). Still open there:
  making the kept name and email anonymous after 7 years. Accounts nobody has signed in to for 3 years are
  emailed and closed 30 days later since 22 Dec 2026. Buying a package from the coach's booking page was built 22 Dec 2026.
- **Slice 7, the student app** (`docs/superpowers/plans/2026-12-11-student-app.md`), in order: A5 the
  card (the server is built, 16 Dec; the app's screens are built, 16 Dec: "Your card" from Account, Pay now,
  adding or changing a card and the bank's approval in Airwallex's own card screen, the browser build's line to
  hicoach.app; widget tests only, waiting on the card trial on a real phone; 17 Dec: every card, owed-lesson and
  bank-approval button in booking, a skipped week, a lesson link, a class, a package link and "Your packages" opens
  these screens, and since 22 Dec a package's bank approval is in the app too); A6 booking; A7 what the coach sends (a group class's page and its screen in the app are built, 12 Dec;
  joining a class is built, server and screen, 16 Dec; buying a package is built, server and screen, 16 Dec; accepting in the app is built, server and screen, 16 Dec,
  with the card and the bank's approval in the app's A5 screens); A8 messages (the server is
  built and tried on the test site, 12 Dec; the screens are built and tried on the test site in the published
  app as Lisa, 12 Dec, with Daniel answering through the coach API: the unread number on the Messages tab and on
  Daniel's row, opening the chat, sending, Daniel's answer arriving without a reload with "Seen", "Report or
  block" opening, blocking and unblocking, the number gone after reading, and "Message" on Home's coach card
  opening the chat; not tried there: sending a report, a lesson card's buttons, "Earlier messages", the state
  with no WhatsApp number, the 20-second fallback, tapping the WhatsApp line, and moving through the screen with
  a keyboard); A9 Account, in five pieces (1 Account and children, the server, built 12 Dec, tried on the test
  site 12 Dec through the API as Lisa and Daniel: Lisa's Account rows; the children screen with Chloe kept on
  the list; adding, changing and removing a child, with the Account line reading "Chloe and Ethan M" in
  between; the three refusals for a name used twice, no name and a year not offered; "Add another parent"
  giving a link and the same link when asked again; Chloe refused removal; Daniel refused another family's
  child with "That child isn't on your list."; signed out refused; Daniel's own tab with no child. Not tried
  there: Tom as a second parent and removing a parent, the 4-parent limit, a switched-off account, a holiday's
  dates, and the Google Calendar row (it is switched off on the test site); 2 its screens, with changing the
  WhatsApp number, built 12 Dec, not tried on the test site yet; 3 holidays: the server and its screens
  built 12 Dec, the screens tried on the test site 12 Dec in the published app as Lisa; 4 another time for a
  skipped week: the server built 12 Dec and tried on the test site 12 Dec through the API as Daniel and
  Lisa, its screen built 12 Dec and tried on the test site 12 Dec in the published app as Lisa, at phone
  width (390), with Daniel answering through the coach API: Lessons listed both skipped weeks (Sat 26 Dec and
  Sat 9 Jan) with "Pick another time by …"; the 9 Jan card opened the app's own screen: the three intro
  lines, five "Suggested" times, then Daniel's free times by day; Tue 15 Dec, 5:00 pm was picked (read aloud
  as "…, chosen") and "Ask Daniel" tapped; the request's lesson page opened: "Daniel hasn't confirmed yet …"
  and "S$20 is held on your card, not taken.", with "Take back request"; nothing opened outside the app;
  Daniel saw the request on his Requests and declined it; Lisa's lesson then read "Not booked" with "Daniel
  couldn't take this time." and no hold line, and the week was open to pick again. Not tried there: the card
  page opening for a refusal (Lisa has a card; tests cover it), the bank's approval, a coach who takes one
  time only, no free times, large text, and a screen reader; 5 Google Calendar: the server built 12 Dec and
  tried on the test site 12 Dec through the API as Lisa and Daniel, where connecting is switched off: Lisa's
  screen with "Google Calendar", the intro line, her sample connection ("Connected to …") with the line about
  deleting a lesson in Google Calendar, the Apple Calendar line with "Google's page", and Disconnect, shown
  although connecting is switched off there; opened with `?calendar=connected`, "Google Calendar connected.
  Your lessons appear in it within a minute."; connecting refused with "Google Calendar can't be connected
  here yet." (`calendar_off`); Daniel's login on the student screen showed his own connection, Lisa on the
  coach's calendar was refused, signed out refused. Not tried there: connecting for real and coming back from
  Google (no Google keys on the test site), disconnecting (it would end Lisa's sample connection), and the
  lost-access alert. Its screen built 12 Dec and tried on the test site 12 Dec in the published app as Lisa
  at phone width (390), where connecting is switched off: the Account tab leaves the Google Calendar row out
  while connecting is switched off, as the spec says; the screen opened as Google's return opens it
  (`/my/account/calendar?calendar=connected`): the Ink band with "Google Calendar" and the intro, the green
  line "Google Calendar connected. Your lessons appear in it within a minute.", the account box "Connected to
  …" with the line about deleting a lesson in Google Calendar, the Apple Calendar line with "Google's page",
  and the box "Disconnecting takes your coming lessons out of Google Calendar." with Disconnect; Disconnect
  opened the sheet "Disconnect Google Calendar?" with the red Disconnect and "Keep it", and "Keep it" closed
  it and changed nothing (nothing was disconnected); a result the server doesn't send (`?calendar=bogus`)
  showed no line, and nothing opened outside the app. Not tried there: connecting for real and coming back
  from Google (no Google keys on the test site), disconnecting, the "off" part (Lisa has a connection), large
  text and a screen reader). With this, A9 (Account, five pieces) is built and tried;
  A10 when something goes wrong, in three pairs, each a server piece then its screen: (1) weather, (2) "My
  coach didn't show up", (3) Disagree with photos and PDFs. A10, 1 the server (`/api/v1/student/lessons/:id/weather`,
  hicoach.app's "Report weather" page through `Weather::StudentReport`, and "Report weather" on the lesson's
  screen) built 12 Dec and tried on the test site 13 Dec through the app's API as Lisa and Daniel (Lisa
  booked Chloe a lesson with Daniel that morning and Daniel accepted it; her lesson then offered "Report
  weather" inside the 1.5 hours before it; the screen before the start asked "Ask Daniel to cancel for the
  weather?", said the lesson is still charged and the whole 1 h comes back as credit, and that Daniel can
  answer until 11:00 am or it is accepted, with no times and "Ask to cancel"; sending gave "Daniel has your
  weather report. You'll be told when Daniel answers." and the line "You asked Daniel to cancel for the
  weather. …"; sending again was refused and changed nothing; Daniel's lesson showed "Lisa asks you to cancel
  for the weather. …" with "Answer by 11:00 am" and agree and decline; he agreed, and agreeing again was
  refused ("That weather report has already been answered."); Lisa's lesson then said "Cancelled" and "Daniel
  cancelled this lesson for the weather on Sun 13 Dec. It is charged, and 1 h of credit comes back to book
  with Daniel again.", with no Report weather button. Not tried there: a report during the lesson, Daniel
  saying no, a report left unanswered, the reminders and Daniel's pop-up, and the charge and credit themselves,
  which tests cover). A10, 1's screen (`/my/lessons/:id/weather`, opened from the lesson's "Report weather"
  tile) built 13 Dec and tried on the test site 13 Dec in the published app as Lisa at phone width (390)
  (Lisa booked Chloe a 9:00 am lesson with Daniel that morning and Daniel accepted it; in the app the lesson
  showed Message, Move lesson, Report weather and Cancel lesson; Report weather opened the screen: the Ink
  band with "Ask Daniel to cancel for the weather?", "Today, 9:00 am", Daniel's photo with "Tennis with
  Daniel" and "Chloe, 1 h", the two lines about the charge, the 1 h of credit and answering by 11:00 am, then
  "Ask to cancel" and "Back to the lesson"; "Ask to cancel" brought her back to the lesson with the green
  notice "Daniel has your weather report. You'll be told when Daniel answers." and the line "You asked Daniel
  to cancel for the weather. …", with no Report weather any more, and nothing opened outside the app; Daniel
  then said no through the API, and Lisa's lesson stayed Booked with "Daniel said no to the weather report,
  so the lesson is charged in full." Not tried there: a report during a lesson (picking when play stopped),
  large text and a screen reader). With this, A10, 1 (weather) is built and tried. A10, 2 the server
  (`/api/v1/student/lessons/:id/no_show`, hicoach.app's no-show page through `NoShows::Report` and
  `NoShows::TakeBack`, unchanged, with "My coach didn't show up" and "Daniel is here now" or "Daniel did come"
  on the lesson's screen) built 13 Dec and tried on the test site 13 Dec through the app's API as Lisa and
  Daniel, on Chloe's 9:00 am lesson that morning, paid with 1 h of credit (at 9:11 the lesson offered "My
  coach didn't show up"; the screen asked "Daniel didn't show up?", said Daniel can answer until midnight,
  that the lesson is then cancelled and nothing charged, that it is charged in full if Daniel says it went
  ahead, and that she can take it back if he is late, with "Yes, report it"; reporting gave "Daniel has your
  report. You'll be told when Daniel answers." and the line "You reported that Daniel didn't show up. …" with
  "Daniel is here now"; reporting again was refused and changed nothing; "Daniel is here now" gave "Your
  report is taken back. The lesson goes on as booked." and the report button came back; taking back again was
  refused; reported again, Daniel's lesson showed "Lisa reported at 9:11 am that you didn't show up. If you
  agree, the lesson is cancelled and Lisa isn't charged. You get no penalty point.", "Answer by midnight" and
  agree and decline; he agreed, and Lisa's lesson said "Cancelled" and "This lesson was cancelled because
  Daniel didn't show up. Nothing is charged." Not tried there: Daniel saying no, a report left unanswered past
  midnight, "Daniel did come" after the end, Tom reporting, and the credit coming back, which tests cover).
  Found there and fixed 13 Dec: the cancelled lesson also still said "Daniel said no to the weather report, so
  the lesson is charged in full." from an earlier weather report Daniel had said no to; a cancelled lesson no
  longer shows that line. A10, 2's screen (`/my/lessons/:id/no_show`, opened from the lesson's "My coach
  didn't show up" tile, and "Daniel is here now" on the lesson) built 13 Dec and tried on the test site 13 Dec in
  the published app as Lisa at phone width (390): Lisa booked Chloe a 10:00 am lesson with Daniel that morning
  and Daniel accepted it; at 10:11 the lesson showed Message, Report weather and "My coach didn't show up"; the
  screen showed "Daniel didn't show up?", "Today, 10:00 am", Daniel with "Tennis with Daniel" and "Chloe, 1 h",
  the three lines, "Yes, report it" and "Back to the lesson"; reporting brought her back to the lesson with
  "Daniel has your report. You'll be told when Daniel answers.", the waiting line and "Daniel is here now", with
  Report weather and the no-show button gone; "Daniel is here now" took it back at once ("Your report is taken
  back. The lesson goes on as booked.") and both buttons came back; nothing opened outside the app (not tried
  there: "Daniel did come" after the end, a refusal, large text and a screen reader). With this, A10, 2 is built
  and tried. A10, 3 the server (`/api/v1/student/lessons/:id/disagreement`, hicoach.app's Report page and its
  page for adding files in the same words, through `Disagreements::Write` and `Disagreements::Files` unchanged,
  with the coach API's upload flow; "Report" and "Add photos or PDFs" on the lesson's screen) built 13 Dec and
  tried on the test site 13 Dec through the app's API as Lisa and Daniel: after Chloe's 10:00 am lesson ended,
  Lisa's lesson showed "Report"; the report screen gave the form in hicoach.app's words; an upload link answered
  "Uploads aren't working right now. Try again soon." (no file storage on the test site yet); words alone were
  sent ("Sent. Daniel is told, and HiCoach looks into it."), a second send was refused, Lisa's lesson then showed
  "You wrote" and "Add photos or PDFs", and Daniel's "Lisa wrote" and "Send your side" (not tried there: files,
  Daniel's answer and HiCoach's decision through this path, the 48 hours running out). With this, A10, 3's
  server is built and tried. A10, 3's screen (`/my/lessons/:id/disagreement`, from the lesson's "Report" tile,
  "Send your side" or "Add photos or PDFs"; what each side wrote shown on the lesson with its files; the coach
  app's file picking reused) built 13 Dec and tried on the test site 13 Dec after the merge, in the published
  app as Lisa at phone width (390): Chloe's 9:00 am lesson (Daniel cancelled it for weather, charged, 1 h
  credit back) showed the tiles Message and Report; Report opened the screen: the Ink band with "Report a
  problem with this lesson", "Today, 9:00 am", Daniel's photo with "Tennis with Daniel" and "Chloe, 1 h", the
  two lines (until Tue 15 Dec, 10:00 am), "What happened?", "Add photos or PDFs" with its line, "Add a photo"
  and "Add a PDF", then "Send" and "Back to the lesson"; "Send" with nothing typed showed "Say what happened,
  in up to 1,000 characters." in red under the box; with words typed, "Send" brought her back with the green
  notice "Sent. Daniel is told, and HiCoach looks into it.", the Disagreement box ("Daniel is told and can send
  their side. Then HiCoach decides.", "You wrote" and her words) and "Add photos or PDFs", and Report was gone;
  the 10:00 am lesson, reported earlier through the API, showed the same box with her words, and "Add photos or
  PDFs" opened the screen for adding files; nothing opened outside the app (not tried there: sending files, as
  the test site has no file storage, Daniel writing first, HiCoach's decision, large text and a screen reader).
  With this, A10 (three pairs) is built and tried.
  Piece 7, links that open the app and Android's install referrer (`mobile/lib/app/web_links.dart`,
  `install_referrer.dart`, the manifest's App Links and `Runner.entitlements`; the store links on the booking
  page and the lesson link page, `Student::AppOffer`), built 13 Dec, not tried on a phone yet: it needs a
  Codemagic test build on a real iPhone and Android phone (Joshua's; see "Things only Joshua can do"). Its
  web part was tried on the test site on 13 Dec, signed out, at phone (390) and computer (1280) width: at the
  foot of Daniel's booking page, "The HiCoach app" box with "See your lessons, book and message your coach on
  your phone.", the buttons App Store and Google Play (the Google Play address names Daniel as the coach) and
  "On an iPhone, tap the link again once the app is installed, and this page opens in it."; at the foot of a
  lesson link page Daniel sent through the coach API, the same box with a plain Google Play address and "… and
  this lesson opens in it."; no sideways scroll and no console errors. Not tried: the app side (links opening
  the app, the install referrer), which needs a real phone.
- **Slice 8 (built 13 Dec 2026):** push notifications, the alarm when the app is closed (on silent it shows with no sound), the
  reminder schedule, the coach's daily briefing, the student's lesson reminder, and the settings screen. The
  plan, `docs/superpowers/plans/2026-12-13-slice-8-notifications.md` (13 Dec), cuts it into 12 pieces:
  1 the phone a sign-in uses (server); 2 Firebase in the app, asking once; 3 sending through Firebase, with a
  stand-in that records what would be sent and a "Phone notices" section in the admin panel; 4 opening a push
  in the app; 5 words for every notice, and chat messages; 6 the reminder schedule; 7 the lesson reminder and
  the daily briefing (server); 8 the alarm when the app is closed; 9 the briefing screen; 10 notification
  settings; 11 people with the app leave the urgent emails; 12 the list of notices.
- **Slice 9:** Apple Calendar through the phone. The plan, `docs/superpowers/plans/2026-12-13-slice-9-calendars.md`
  (13 Dec), cuts what is left into 8 pieces: 1 the iPhone's calendar connection and its busy times (server); 2 what
  the iPhone's HiCoach calendar holds (server); 3 the words for an iPhone's calendar (server and hicoach.app); 4 the
  iPhone's calendars reached from the app; 5 Apple Calendar on the coach's calendar screen; 6 on the student's; 7
  the card after a first booking, in the app (server, then app); 8 the privacy policy's Apple Calendar part.
- **Slice 11:** hicoach.app/explore and "Find a coach"; reviews and ratings; favourites; coach tags; the
  verified badge shown to students; coaches at 5 penalty points left out of search; promo codes, HiCoach's
  and coaches' own; banners.
  Decided by Joshua on 12 Dec 2026: reviews, favourites and promo codes are built in v2, and v1's are
  imported once their tables exist (the findings, 9.1).
- **Slice 15:** the import from v1, the rest of piece 2 and pieces 3 to 13 of
  `docs/superpowers/plans/2026-12-12-v1-import.md` (piece 1, the frame and logins, and piece 2's Google and
  Apple sign-in and switched-off accounts are built), and its rehearsals; moving saved cards from Stripe; cards that
  don't move; the 2-year archive in `docs/data-retention.md` (the daily
  clean-up of notices, chat text and chat reports is built, 20 Dec 2026); the terms and privacy policy, with the line that HiCoach keeps the
  interest; the cutover night.
  Added 12 Dec 2026 from the findings' section 9: the credit value "moved from the old app" (9.4); the 2
  weeks of grace for cards that did not move, with imported lessons inside 24 hours (9.11; built 21 Dec
  2026, `Payments::CardGrace`); asking a
  moved person with no name for one at first sign-in (9.14; built, #469). For the rehearsal copy: the GitHub button
  "Run the rehearsal import", which must carry the site's `HICOACH_REHEARSAL_DATABASE` setting and take
  the keep list from a secret; new code on the rehearsal site from GitHub, with a way to sign in to it.
  Built 12 Dec 2026: the import replaces every email address and phone number on the rehearsal site
  (`docs/deploy/rehearsal.md`, "The import replaces every contact"). Before the first import on the real
  copy, Joshua runs `bash rehearsal.sh site` once so the site has that setting.
- **The app itself:** crash reports (Sentry) are built and switched off, for the server and the app (23 Dec 2026, #683 and
  #688). They wait on a sentence in the privacy policy and on `docs/deploy/joshua-steps.md`, section N; then
  `SENTRY_DSN` is added to `.github/workflows/staging.yml` (`codemagic.yaml` has it). Firebase Analytics isn't built. Until
  crash reports are on, a problem the server catches and carries on from is written to its log as a line that starts "Error report:" (built
  22 Dec 2026; before that these reports reached nobody; `docs/deploy/joshua-steps.md`, section L). The "Update required" screen is built,
  22 Dec 2026 (tests only; not run on a phone). Staff set the oldest version allowed on the admin panel's
  "App versions" page (22 Dec 2026; tried on the build machine in a browser at 1280 and 390 wide), so no
  deploy setting holds it any more. What remains for it: a try on an iPhone and an Android phone from a test
  build. The last
  loaded Home and Schedule kept for when there is no signal is built for the coach, 20 Dec 2026 (tests only;
  not run on a phone with the signal off).

### The eight stories

Each story gets an automated test that walks it across the sides (the coach app's API, hicoach.app's pages, the
admin panel), in `backend/test/integration/stories/`, and then a try on the test site. Started 16 Dec 2026.

| Story | Test | On the test site |
| --- | --- | --- |
| 1. Daniel sends Lisa a lesson link, Lisa confirms and saves a card, the lesson ends, Lisa is charged, the money shows in Daniel's wallet and in the admin panel | Built 16 Dec (`lesson_link_to_payout_test.rb`): no dead end. A wrong charge, a missing wallet line and money available a day late each make it fail | Not tried yet |
| 2. Lisa books from Daniel's page, Daniel accepts, and both get told | Built 16 Dec (`booking_accept_test.rb`): no dead end. Both are told by push and in the app's notice list, with no email, as the spec's "Channels" (9 Dec) says. A notice sent to the wrong person or of the wrong kind makes it fail | Not tried yet |
| 3. Lisa cancels late and Daniel is paid; Daniel reschedules and Lisa answers; rain cancels a lesson | Built 16 Dec (`cancel_move_rain_test.rb`, three parts): no dead end; code and spec agree on all three. Not covered: Lisa's own weather report that Daniel agrees to, and a move more than 6 days out (the hold is let go and placed again) | Not tried yet |
| 4. Lisa buys a package and uses its credit; Daniel sees the credit run down | Built 16 Dec (`package_credit_story_test.rb`): no dead end. Lisa buys 10 h on the package link, books Chloe from Daniel's page with nothing held, and 9 h shows on her hicoach.app Home, in the app and on Daniel's Students tab from booking; after the lesson Daniel's page for Chloe says what he earned, the per-hour amount he was told when he made the package. Credit that doesn't go down makes it fail | Not tried yet |
| 5. Daniel and Lisa chat, and a lesson made from the chat appears for both | Built 16 Dec (`lesson_from_the_chat_story_test.rb`): no dead end. Lisa writes on hicoach.app, Daniel answers and sends a lesson card from the chat, Lisa accepts from the card, and the card reads "Confirmed" on both sides with the lesson on both schedules. A missing "Lesson link accepted" notice makes it fail | Not tried yet |
| 6. Lisa disagrees about a lesson, staff decide in the admin panel, and both see the outcome and the money move | Built 16 Dec (`disagreement_test.rb`, three parts: staff give back 30 min, staff leave it as it is, a no-show charged after all): no dead end. The admin steps run with Google sign-in stubbed. A wrong refund, a missing notice and money released while the disagreement is open each make it fail. Not covered: refunds paid partly with credit, a failed refund sent again, and weekly lessons | Not tried yet (admin steps can't run on the test site) |
| 7. Chloe joins a group class, with the waiting list | Built 16 Dec (`group_class_test.rb`, five parts: Daniel makes the class, Lisa joins Chloe and it is charged; a full class with the waiting list and a place given up free; Chloe giving up late after the list has closed; a declined card passing the place to the next in line; a place from the list given up free for an hour). No dead end. The two waiting-list choices were built 16 Dec 2026: the story's people pick "Join automatically", which stops 3 hours before the class, after which those still in line are told of a place and the first to join has it; "Tell me when there's a place" is covered by `waiting_list_test.rb` and the page and API tests. A wrong hold amount, a wrong waiting-list order, a place given to the wrong person and a late place not freed when someone takes it each make it fail. Not covered: a place that needs the bank's approval, a weekly class's list, and the class's weather stop | Not tried yet (the money steps need Airwallex's test system) |
| 8. Daniel withdraws, and staff see the payout | Built 16 Dec (`withdraw_payout_test.rb`): no dead end. It covers a withdrawal approved on Sunday and paid, the withdraw-by deadline on both sides, refusals (money still in its 48 hours, no bank account, a second ask), and a payout the bank turns away being sent again or going with the next Sunday's list. The admin steps run with Google sign-in stubbed. A wrong amount, a missing staff row, the 48-hour rule and a wrong notice address each make it fail. Not covered: a wallet below zero after a chargeback, holding a payout back, and the balance refusal (the admin Payouts tests have those) | Not tried yet (admin steps can't run on the test site) |

The admin panel's steps run only on a computer with Google's sign-in stood in for, never on the test site
(staff sign in with Google only).

### Questions for Joshua

- From the many agents of 23 Dec 2026. Nothing is changed until you answer; each is told in full in
  `docs/decisions-to-check.md` under its number.
  1. M200 (money): which month a lesson that ends at midnight on the last day counts in. Recommended: the month of the
     lesson.
  2. P4 (privacy): a sentence about crash reports in the privacy policy, before they are switched on.
  3. P20: may Lisa remove a parent that Tom added, once she has removed Tom? Recommended: yes.
  4. P21: should the admin panel's searches stay out of the web address? Recommended: yes.
  5. P22: should only someone who approves payouts be able to switch off another? Recommended: yes.
- The booking and payment sweep (22 Dec 2026). Each is built on the cautious side or left as it was.
  1. A late cancellation whose card says no. Lisa cancels a S$80 lesson 3 hours before it, nothing was held, and her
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
  6. A package that renews while another still has hours. Lisa has two packages with Daniel, books the last hour of
     one and pays S$750 for its renewal with 5 hours of the other unused. Reply "wait" to renew only once all her
     hours with Daniel in that sport are booked, or "leave it". Recommended: wait.
  7. A promo code with PayNow. Reply "allow", with the code given back when the PayNow code isn't paid within 30
     minutes, or "card only" (built). Recommended: allow.
  8. A coach is removed more than 90 days after a PayNow purchase, when Airwallex can't send the money back. Reply "by
     hand" for HiCoach to pay by bank transfer and mark it done, or tell me another way. Recommended: by hand.
  9. A coach is removed while a PayNow code is open, and the student then pays. Reply "send it back" or "credit"
     (built). Recommended: send it back. For a paused package or a cancelled link the credit stays.
  10. A saved card that has expired, with lessons booked. Home on hicoach.app says so. Reply "tell them" to also send a
     notice about a week before the card is needed, or "no". Recommended: tell them.
  11. "Your package renewed", "1 hour left" and "didn't renew" are told in the app and on Home, and not by email. Reply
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
  1. A group class where the coach doesn't turn up. A student can report this for a lesson, but not for a class. The
     class charges each student when it ends. Example: 4 students paid S$25 each, and Daniel never came. Today they
     can only write to HiCoach, and staff give the money back by hand. Reply "build it" for the same button as on a
     lesson. Then say if one student's report should give money back to all 4 students ("everyone", recommended,
     once Daniel accepts it or staff agree) or only to the student who reported ("reporter only").
  2. Rain during a group class. Only the coach can say that weather stopped it. Reply "students too" to let a student
     report it, as for a lesson, or "coach only" (recommended) to leave it.
  3. The price of one lesson. A coach can change their hourly rate, but not the price of one lesson that is already
     booked. Example: Daniel wants to give Marcus tomorrow's S$80 lesson for S$60. Reply "lower only" (recommended:
     the student needn't agree, and the card pays the lower price), "both ways" (a higher price waits for the student
     to agree), or "no".
  4. When the bank stops HiCoach using a saved card. The next lesson's hold fails and the student is asked for another
     card then. Reply "tell them at once" (recommended) to tell the student on the day the bank does it.
  5. When staff settle an unpaid lesson: they mark it paid, or HiCoach pays the coach for it. Nobody is told today,
     and the lesson's screen says it to the coach. Reply "tell the student" (recommended, only when it is marked
     paid), "tell both" or "tell nobody".
  6. Urgent problems. Staff see them only when they open the admin panel: a chat report, a disagreement, or money that
     needs a person. Reply with the email address that should get them, and "at once" or "once a day".
  7. Files on a disagreement aren't checked for viruses. Only the two sides and staff can open them, and only photos
     and PDFs are taken. Reply "fine" (recommended for launch) or "check them", which needs a paid service.
  8. "Only cards from Singapore can be used" shows when a card is refused, and on "Your card". The lesson link page
     doesn't say it before the student types a card. Reply "add it" (recommended) or "leave it".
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
  1. The wallet. "Paid on the next Sunday as usual" is built as HiCoach asking for the withdrawal in the
     coach's name when they close, and every hour after for money that arrives later, because only the coach
     can ask for a payout and a closed coach can't sign in. Staff still approve it with the Sunday payouts.
     Reply "yes" to keep it, "by hand" for staff to pay closed coaches themselves, or "once" to pay only what
     was there at closing. Recommended: yes.
  2. Earnings still pending, and any lesson or class that ended less than 48 hours ago, stop a coach closing
     until the 48 hours a student has to disagree are over. Reply "yes" to keep it, or "let them close" and the
     hourly run pays the money later. Recommended: yes, until it is decided who answers a disagreement for a
     coach who has left.
  3. Requests waiting for the coach, and lesson links, new times and package links the coach sent that nobody
     has answered, stop a coach closing. Reply "yes" to keep it, or "close them" to decline and cancel them all
     when the coach closes. Recommended: yes.
  4. A payout on hold or turned away by the bank, and money in the wallet with no bank account, stop a coach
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
  1. A child's profile when the last parent closes. It is kept, with the child's lessons, and nobody can
     open it. The retention policy has no row for a child's profile. Should it be deleted or made anonymous
     when no parent is left, and when?
  2. The saved card's own record (brand, last 4 digits, expiry) and the customer record at Airwallex. Both
     are kept at closing, because payment records point at them and the policy's "at once" list doesn't
     name them. Should they go, and should the policy say so?
  3. "Remove the person from search and from other people's lists" (the policy, "Closed accounts", point 1).
     A closed student stays in their coaches' Students lists with their past lessons, as a switched-off
     student does. Should they leave those lists, and what does the coach then see for past lessons?
  4. The name, email, WhatsApp number and the Google or Apple id are kept at closing, as for a coach (P1 in
     `docs/decisions-to-check.md`).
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
- Promo codes, a limit on what HiCoach pays for one use: there is none (built that way, 22 Dec). HiCoach's
  part grows with the coach's price, and a coach can set a price up to S$1,000 an hour. Example: a coach sets
  S$1,000 an hour, a friend with a new login books 2 hours with a 100% HiCoach code, the lesson ends on its own,
  and HiCoach pays the coach S$1,927 with no student money at all. What limits it today: once for each login,
  the code's total uses, its coaches, sports and lesson days, and the days before Sunday's payout. Recommended:
  a most-HiCoach-pays amount on each code (say S$80), and "Paid to coaches" in the admin panel shown for each
  coach. Until you answer, make percentage codes with a small "most uses", or use an amount off (S$20 off)
  in place of a percentage. Reply with the cap you want, or "no cap".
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
- Airwallex's card screen took money that HiCoach only meant to hold for a lesson still ahead. Should HiCoach
  send it back at once, as it already does for money taken after a class payment was given up
  (`GroupClasses::PayMonth.after_failing`)? Recommended: yes, send it back and hold the card again. Until then,
  staff are told by an error line (16 Dec, the card API).
- Which of the student pages' other 17 design findings should be fixed?
- The points still marked Recommended in open decisions 32, 33 and 34 stand until he changes one.
- Which of the coach screens' 25 design findings should be fixed? (docs/reviews/2026-12-16-coach-screens-design-audit.md)
  The build loop fixed 3 (a lesson's buttons split words), 4 (an off switch) and 5 (text boxes' edge) on 20 Dec,
  as they break `docs/brand.md` and the antislop rules; 3's fix also ends 1's "Messa / ge" on a lesson. The rest
  still wait on you.
- Which of the student app's design findings 3 to 6 should be fixed? (docs/reviews/2026-12-20-student-app-design-audit.md:
  an empty Your packages with no next step, Your card in the browser with no link, two kinds of back control,
  the notifications list's own header.) The build loop fixed 1 and 2, which broke the large-text rule.
- Should hicoach.app's home page swap its app screens, which are cut from the Screen Specs mockup, for photos of
  the built app? (docs/reviews/2026-12-21-hicoach-app-pages-recheck.md, finding 2.) The mockup's booking screen
  says "session", "Review & confirm" and "1.5h", where the app says "lesson" and "1 h 30 min"; the app can be
  photographed in the browser build with the sample data, and `website/tools/screens.py add` swaps a screen
  without touching the page. Recommended: swap them once the coach app's screens stop changing. Nothing waits on it.

### Decisions made for Joshua

- Money decisions to check before launch (22 Dec 2026), from a student or parent closing their own account.
  You had not answered the eleven questions above, so each is built on the side that moves no money. Each is
  in `docs/requirements.md`, "A student or parent who leaves", points 1 to 18, and in
  `docs/decisions-to-check.md` as M60 to M69:
  1. Unused credit of every kind stops closing, and closing pays nothing back and takes nothing away
     (point 2).
  2. Lessons, weekly lessons, class places, a lesson still being charged and the 48 hours after a lesson
     stop closing. Closing cancels nothing, so nothing is charged or waived by it (point 3).
  3. Money owed, a report or disagreement not settled, and an open card dispute stop closing (point 4).
  4. Requests, links and waiting-list places are cancelled free at closing, and packages stop renewing
     (point 5).
  5. The saved card can no longer be charged: its permission at Airwallex is taken away, with another try
     every hour if Airwallex can't be reached (point 6).
  6. Credit that reaches a closed account later is not paid back by itself. Staff read it on the Payouts
     page (point 16).
  7. A login that is both a coach and a student closes once, with both sides clear (point 1).
  8. A package payment not finished is given up at closing: an amount held on the card is let go, no credit
     is given, and a promo code's use it was keeping comes back at once (point 18).
  The other choices are wording and placement: the screen's sentences, the row on Account, the link and page
  on hicoach.app, the "Closed" mark in the admin panel, what a coach reads in the chat, "A former student"
  on a review (points 7 to 15 and 17).
- Money decisions to check before launch: a package payment taken once (22 Dec 2026). The choices are in
  `docs/requirements.md`, "Lesson packages", "A package payment is taken once", and four are in
  `docs/decisions-to-check.md` as M56 to M59:
  1. A press whose price changed since the page was drawn charges nothing and shows the new price, whether
     the price went up or down.
  2. An earlier try whose money was already taken is the purchase, at the amount it was pressed for, even if
     the price has changed since. Money only held is let go when the price has changed.
  3. When Airwallex can't say what became of an earlier try, the new press is refused and nothing is charged.
  4. Money taken for a try that is not a purchase goes back to the card in full and gives no credit.
- Money decisions to check before launch: a coach's code on a package (22 Dec 2026; slice 11, piece 15). 28
  choices are in `docs/requirements.md`, "Promo codes", "A coach's code on a package". Five are the money
  points under "Questions for Joshua" (a price under the lowest, a free package, renewals, when a use counts,
  money given back). Four more touch money or limits, so check these too:
  1. The fee and the coach's share are worked out on what the card paid: S$955 with S$40 off brings the
     coach S$876.56, and each hour of that credit is worth S$87.65.
  2. A code that is stopped or reaches its limit after the student pressed the button still comes off that
     purchase.
  3. "Once for each login" is once for the code: used on a lesson, it can't be used on a package.
  4. One of HiCoach's codes is always refused on a package, whatever its own settings say.
  5. On hicoach.app the button pays for the code that was applied and takes the amount it shows. A code typed
     and never applied takes nothing off.
  6. A payment the bank wants to approve keeps its use of the code, so the bank's form asks for the price the
     student pressed even when the code stopped in between (question 4 under "Questions for Joshua").

  7. A kept code stands for the price the student pressed: after a change of the package's price it is
     refused. It is kept for 2 days from when it was first counted, however often the student tries again.
  8. Across a change of HiCoach's fee, a purchase with a code keeps the fee of the day it was made, and a new
     try after the bank asked to approve takes the fee of its own day.

  Each is in `docs/decisions-to-check.md` as M32 to M35 and M47 to M55.

  The rest are wording and layout: where the row sits, "Apply", the sentences, what the coach reads.
- Money decisions to check before launch: changing the fee (22 Dec 2026). The admin panel's "Fee" page was
  built with the five recommendations as written and 19 more choices, each in `docs/requirements.md`,
  "Changing the fee, built 22 Dec 2026". Eleven of them move money or decide who is told, and are asked one by one
  under "Questions for Joshua" above: weekly lessons already on the calendar keep the old fee; a request
  accepted after the change keeps the old fee; a group class has one fee for every place; a package under
  its new lowest price can't be sold until the coach sets a price; the lines under a price use today's fee;
  the limits of 0% to 20% and S$0 to S$10; cancelling until an hour before the start; who is told and that
  the email has no stop link; the terms and the website; a weekly lesson asked for before and accepted after
  takes the new fee; credit with nothing behind it is valued at the fee of the lesson it is used on. Nothing
  that existed before this was built moved by a cent: every lesson, class and purchase has the fee HiCoach
  started with. The same decisions are in `docs/decisions-to-check.md`, M41 and M70 to M83.
- Money decisions to check before launch (22 Dec 2026), from a coach closing their own account. Your words
  decide who can close and what closing does; these fill what they left open, each on the side that moves no
  money, and each is in `docs/requirements.md`, "A coach who leaves", points 1 to 16, with its question above:
  1. HiCoach asks for the payout of a closed coach's wallet itself, at closing and every hour after (point 7).
  2. More than you named stops a coach closing: money still pending and any lesson or class that ended less
     than 48 hours ago, requests and links nobody has answered, a lesson still being charged or decided, a
     payout on hold or turned away, money with no bank account, credit of every kind, and, for a login that
     is also a student's, whatever is outstanding on its student side (points 2 to 4).
  3. Credit that reaches a student after the coach closed is not paid back by itself: the wallet is held, the
     Payouts page lists the coach, and staff remove the coach to pay it back (points 15 and 16). If nobody
     does, the credit expires after its year and is paid to the closed coach (question 16 above).
  4. Nothing collects a closed coach's wallet that goes below zero later. A payout the bank turns away after
     closing, and money that reaches a closed coach with no bank account, wait for staff, who read them on
     the Payouts page (questions 11, 12 and 17 above).
  5. Deleted at closing: only the retention policy's "at once" list. A file storage can't delete is tried
     again every hour and shown to nobody; calendar tokens are forgotten at once whatever Google answers
     (point 8).
  The other choices are wording and placement: the typed word CLOSE, the screen's sentences, the Settings row,
  the "Closed" mark in the admin panel, what a student reads in a closed coach's chat (points 1, 5, 6, 9 to 14).
- Money decisions to check before launch: a student disputing a package payment with their bank (22 Dec 2026).
  Your rule is built; where it says nothing, the cautious version is built and the question is in "Questions for
  Joshua". What is built for each: (1) the credit is taken when the bank takes the money, before it rules, as
  for a lesson, and goes back if the dispute is won; (2) a used hour is owed at the coach's share, not the price
  paid; (3) credit a booked lesson holds stays with the lesson, and is owed once the lesson is taught; (4) unused
  credit past its last day stays the coach's and nobody is asked for it; (5) a dispute of part of the payment
  moves nothing, staff settle it by hand; (6) no card is tried for what the student owes, staff mark it paid to
  HiCoach; (7) a dispute won after the student paid refunds nothing by itself; (8) money already refunded to the
  card when a coach was removed is not asked of anyone, staff are told the amount on the Disputes page; (9) the
  student's other packages still renew by themselves; (10) HiCoach bears Airwallex's dispute fee. The smaller
  choices (rounding, who is told and in what words, no renewal of the disputed package, more than one dispute of
  a purchase) are in `docs/requirements.md`, "Chargebacks", each as Claude's choice.
- Buying a package from a coach's booking page (22 Dec 2026): 19 choices about the "Buy a package" button, the
  list of packages and its states, on hicoach.app and in the app. Each is in `docs/requirements.md`, "Buying a
  package from the coach's booking page". Five of them are more than wording, so check these first:
  1. A coach's package names, prices and discounts can be read by anyone, signed out, at `/<coach>/packages`.
     Before, only someone sent a link saw them. The coach's hourly rate is already public on the same page.
  2. The list is kept out of search engines.
  3. A coach whose page takes no new bookings offers no packages there either.
  4. Every active package is listed. A coach can't keep one for links only.
  5. "Renew by itself" is ticked on the package page for this way in too, as for a link the coach sent (the
     11 Dec rule, unchanged).
- The code field on the student app's booking screen (22 Dec 2026; slice 11, piece 14, the app): where the row sits
  and when it shows; capitals as typed; the app asks the server 0.4 seconds after typing stops; the answer shows in
  front of the money line; a code that can't be used is refused by the server when the request is sent, with its
  sentence above the button; 40 characters; hicoach.app's hint; a typed code is dropped when the codes have ended.
  Each is in `docs/requirements.md`, "Promo codes", "The code field in the student app's booking screen". Left as
  they are, as matters of taste: the answer to a code is small grey print inside the money line, as on
  hicoach.app; the hint says "once you pick a time" though the app's step always has one; nothing says "checking"
  while the answer is fetched (the button only waits); on a phone the money line may sit under the keyboard while
  a code is typed (not tried on a phone).
Chosen while building, where the spec and the findings did not settle it. Each stands until he changes it.

- Promo codes, piece 13's second part (22 Dec 2026): how HiCoach's part is worked out (what the code took off
  the coach's earning), when it reaches the wallet, the coach's lines, a weekly lesson asked week by week
  against the code's lesson days, the booking page's row for a HiCoach code and the admin panel's "Paid to
  coaches". Each is in `docs/requirements.md`, "Promo codes", "HiCoach's own code on a lesson, and HiCoach's
  part of the price".
- The app's "Update required" screen (22 Dec 2026): the server decides from an oldest version for iPhones and
  one for Android phones; what the screen says and that nothing closes it; a failed check never stops the app; a
  version that can't be read asks for no update; the browser build never asks; the check has no
  limit on how often it is asked. Each is in `docs/requirements.md`, "Decisions from the plan review, 7 Dec
  2026", "The app", "Update required". How to raise the version: `docs/deploy/joshua-steps.md`, K.
- The admin panel's "App versions" page (22 Dec 2026): any staff member sets the oldest version; the page lists
  the versions signed in now; a version newer than every phone signed in is refused so nobody is locked out;
  an empty box allows every version; saving asks once. Each is in the same place in `docs/requirements.md`.
- Promo codes, piece 13's first part (22 Dec 2026): a code comes off one lesson of a request for several, credit
  that pays in full refuses the code, what "the first lesson only" and "a set number of weeks" mean on a weekly
  lesson, when a weekly request's use is given back, and the sentences the student and the coach read. Each is in
  `docs/requirements.md`, "Promo codes", "A coach's own code on a lesson booked from their page".
- Promo codes, piece 12's server part (22 Dec 2026): how a percentage is rounded (its part of a cent is dropped),
  an amount off from S$1 to S$1,000, what "new students only" means on a coach's code, 20 codes running, a word
  not reused, and the sentences the coach reads. Each is in `docs/requirements.md`, "Promo codes", "A coach's own
  codes, the server's part".
- Promo codes, piece 11 (22 Dec 2026): what a code's word can be, a word used once, stopping in place of deleting,
  what the lesson day and time limits measure, the last day, and what a person reads when a code can't be used.
  Each is in `docs/requirements.md`, "Promo codes", "HiCoach's own codes in the admin panel".
- Joshua, 21 Dec 2026 ("agree"): promo rule 9's minimum applies to a price a code brings under S$1.04 but not
  to S$0; the staff who approve payouts may change the fee; "Trial Class" is dropped until promo codes exist,
  then returns as a coach's code for a cheaper first lesson.
- Joshua's answers of 21 Dec 2026 (second reply), all in `docs/requirements.md`: the 18 promo code rules ("Promo
  codes"), so slice 11's pieces 11 to 14 can start; the badge, anonymous reviews, search engines, the fee in the
  admin panel, the two tags, review photos and the Find a coach switch ("Decisions of 21 Dec 2026 (Joshua)"); a
  package button beside "Book"; what closing a coach's account does; and the rest of the package chargeback rule
  (the unused credit is taken from the student, a credit is worth the coach's share, and the student pays for
  credit already used). He left 19 small choices to Claude; each is listed there as Claude's choice.
- The v1 import's piece 3, coaches (21 Dec 2026): weekly hours read as v1's app writes them (UTC moments of the
  coach's local time), "verified" dated from the coach row's last change, a login with two coach rows or a coach
  with two schedules left out and counted, v1's gap between lessons as travel time, special hours on a date left
  out. Each is in the import plan, piece 3, "As built".
- The v1 import's piece 4, students (21 Dec 2026): two student rows for one login are one learner, a phone number
  that doesn't fit v2's WhatsApp format is left empty and counted, the date of birth isn't carried, and a pair met
  through any booking, wallet or weekly lesson. Each is in the import plan, piece 4, "As built".
- Joshua's answers of 21 Dec 2026: (1) Claude may read v1's `db/schema.rb`, reading only ("read it"); the import's
  made-up v1 copies its tables column for column. (2) A disputed package payment the bank rules against HiCoach:
  the coach pays back the value of the credit not yet used (spec, "Chargebacks"; built 22 Dec 2026 on branch
  `claude/package-chargebacks`, with what his words leave open in "Questions for Joshua"). (3) A coach with anything outstanding can't close their account (spec, "A coach who leaves").
  (4) Claude may change the test bucket's CORS settings; with no Google Cloud sign-in here, it is
  `docs/deploy/joshua-steps.md`, B.

- Cards that don't move from v1, 21 Dec 2026 (Joshua's answers to two questions; spec, "Cards that don't transfer"):
  1. A moved weekly lesson that starts within 24 hours of the import, already past its hold deadline: "get the student
     to pay for it at that point in time for that lesson". It isn't cancelled; the student is asked to pay for that
     lesson at once. To build with the lesson import (plan piece 6); how it is asked is its piece's to settle.
  2. A moved student with no Airwallex customer at all follows the rule for a moved student with no card ("yes"):
     reminders to add one, then cancelled 24 hours before the lesson. Built 21 Dec (`User#moved_from_v1?` in
     `CardHoldsJob`). The add-card reminders and the coach's "card missing" flag on the server were built the
     same day (`Payments::CardGrace`); the coach app shows the flag on the lesson card and the lesson screen (also 21 Dec).
- Past stats stay as they were, 17 Dec 2026 (Joshua's own decision, given in the session that built it; spec, "Earnings dashboard"):
  a coach's past stats show their diary as it was on the day, and changing their open hours later doesn't rewrite past
  days. Built the same day: each night every coach's day that ended is saved hour by hour (`Coach::DayHours`,
  `DayHoursJob`), Stats and Earnings read past days from there, and busy times are deleted a day after they end, for
  coaches and students. A lesson cancelled after its day was saved still counts on that day. Days before the first
  night's run use the weekly hours as they were set then.
- The waiting list's two choices, 16 Dec 2026 (Recommended: Claude's choice; spec, "The waiting list: two
  choices", "Built 16 Dec 2026"): neither way is picked for the student; both ways need a saved card; the list
  can't be joined in the last 3 hours (changing way and leaving still can, as the spec says); a place is told of
  only when nobody joining automatically can take it, to each "Tell me" student once until the class fills
  again, and is kept for nobody; changing way keeps the place in line, and whoever changes to automatic pays;
  a weekly class's list gives that week only, a later week's list opens when it is the next class, and
  cancelling a week ends that week's list; those already in line stay "Join automatically", and a wait for a
  whole weekly class moved to its next class.
- Taking monthly payments out of group classes, 16 Dec 2026 (Recommended: Claude's choice): a month already
  paid runs to its end and its classes are not charged again; no new month is taken, and one waiting to be
  paid is dropped with its payment let go; a class the coach cancels in a paid month goes back to the card;
  a payment the bank was approving at the change is still taken if approved; cancelling the entire series
  keeps the place to the end of the paid month, and a class after it given up late costs as any late cancel;
  the monthly tables stay until no paid month has a class left.
- Who is listed in Find a coach, and in what order, 14 Dec 2026 (slice 11, piece 1; Recommended: Claude's choice): a coach is listed once they can be booked (a sport with a rate, weekly hours), unless they have 5 or more penalty points or their account is switched off, and can't leave; the student picks an area from a fixed list of Singapore towns, nothing goes to Google; coaches are measured in a straight line from the area's centre to where their trips start, to the whole km, and one with no position comes last; with an area the nearest comes first, otherwise verified first then an order that changes daily; the search box lists sports with a listed coach, most coaches first, and tags need all to match, 20 a page. Worded in `docs/requirements.md`, "Find a coach, 14 Dec 2026".
- The Find a coach page, 14 Dec 2026 (slice 11, piece 2; Recommended: Claude's choice): the area is a dropdown, tags in the address without a sport are left out, "Show more coaches" adds the next 20 under the ones shown, the empty page's words, and the badge reads "Verified Coach" as `docs/brand.md` decided (the plan's gap choice 9 said "Verified"). Worded in `docs/requirements.md`, "Find a coach, 14 Dec 2026". The website's "Find a coach" links stay as they are until the backend is live, rather than point real visitors at the test site's made-up coaches (roadmap, "To fix").
- The coach on the booking page, 14 Dec 2026 (slice 11, piece 3a; Recommended: Claude's choice): the badge's line reads "HiCoach has checked this coach." (its wording waits on Joshua, as a public claim); the showcase video is a "Watch Daniel's video" button and loads nothing until pressed; its signed link is the photo's kind (made for 6 hours and handed out for 5, so a page has at least an hour), and a page left open past that says "This video didn't load. Reload the page to try again." when play is pressed. Worded in `docs/requirements.md`, "Find a coach, 14 Dec 2026".
- The coach on the app's booking screen, 14 Dec 2026 (slice 11, piece 3b; Recommended: Claude's choice): a tap on the badge shows its line under it; the video opens on a screen of its own and plays once loaded on a phone, and waits on Play in the browser; one that doesn't load says "This video didn't load. Go back and open the coach's page again." with Back, the app's own words, as the API has none for the app. Worded in `docs/requirements.md`, "Find a coach, 14 Dec 2026".
- Writing a review, 14 Dec 2026 (slice 11, piece 4; Recommended: Claude's choice): a lesson counts as taught once its end has passed and it wasn't cancelled or declined, a class place once it was confirmed and the class ended; a coach can't rate themselves and a switched-off coach can't be rated; the coach's notice comes for a first review only, not a change or a review written again after deleting, and has its own switch (`review_notices`, on unless turned off); the refusal names the coach twice instead of "him"; deleting asks nothing first; a refused save keeps what was typed. Worded in `docs/requirements.md`, "Find a coach, 14 Dec 2026".
- Showing reviews and the coach's report, 14 Dec 2026 (slice 11, piece 5a; Recommended: Claude's choice): the average rounds half up to one decimal; the last changed review comes first, and staff hiding or showing one doesn't change its day; "Mary Ann Tan" shows as "Mary T."; the booking page shows the newest 5 after the times, with the rating under the heading as a link to them, and no section with none; the reviews page has its own rate limit; the report's reason is optional, a report sent again while one is open keeps the first, and a report of a review staff already hid keeps nothing and reads the same line, so the coach isn't told it was hidden; every hiding and showing again is kept in its own record (`review_moderations`) while the review keeps only the hiding in force; deleting a review takes its reports with it. Worded in `docs/requirements.md`, "Find a coach, 14 Dec 2026".
- After a second review of piece 5a, 14 Dec 2026 (Recommended: Claude's choice): a hiding outlives the review, so the record (`review_moderations`, kept by author and coach) stays when the review is deleted, and a review written again after a hidden one was deleted starts hidden with the same staff, time and reason, tied to the kept record with no new row, while one shown again first shows as usual; the author is never told; a one-word name not made only of letters (hyphen and apostrophe allowed), such as "ana.lim1990", shows as "A."; the letter after the first name is from the last word with a letter in it ("Lisa Moh (mum)" is "Lisa M."). Worded in `docs/requirements.md`, "Find a coach, 14 Dec 2026".
- Reviews in the admin panel, 14 Dec 2026 (slice 11, piece 5b; Recommended: Claude's choice): "Reviews" in the bar counts open reports; "Reported" oldest first and "Dealt with" most recent first, as reported chats have; staff see the author's full name; the coach's page lists the newest 20 reviews, shown and hidden, with each hiding and showing again, and a link to all; any staff member can hide, show again and leave a report, as with chat reports; nobody is told. Worded in `docs/requirements.md`, "Find a coach, 14 Dec 2026".
- Reviews in the app, the student's side, 14 Dec 2026 (slice 11, piece 6a; Recommended: Claude's choice): the app shows hicoach.app's words as the server sends them; Save works with no star picked so the server's "Pick 1 to 5 stars." shows; the rating sits under the coach's name in the booking screen's band, not as a link; "Show all reviews" opens a reviews screen with "Older reviews" adding 20 at a time; deleting a review of a switched-off coach goes back to Home. Worded in `docs/requirements.md`, "Find a coach, 14 Dec 2026".
- Reviews in the app, the coach's side, 14 Dec 2026 (slice 11, piece 6b; Recommended: Claude's choice): "Reviews" is a row in the Profile part of "Your profile and settings" with the rating under it, and a new review's notice opens the same screen; a reported review says "You reported this review. HiCoach will look at it." in place of Report until staff deal with it; the empty screen says "No reviews yet. Students who have had a lesson with you can rate you from their lesson."; the Notifications switch reads "New reviews" and "When a student rates you.", and shows in the browser too, as it also stops the notice in the list. Worded in `docs/requirements.md`, "Find a coach, 14 Dec 2026".
- Favourite coaches, 14 Dec 2026 (slice 11, piece 7; Recommended: Claude's choice): the heart is a 48px button named "Add Daniel Reyes to your favourites" or "Remove Daniel Reyes from your favourites", outlined in Grey or filled in Emerald, and comes back to the page with Find a coach's filters, at the coach's card; "Your favourites" sits above "Coaches" on the first page, A to Z, whatever sport and tags are picked, and a favourite also stays in the list; a switched-off or closed coach is left out but kept, so they come back when bookable again; signed out, the heart opens a sign-in page that comes back to the page, and nothing is added on the way; the app's `PUT` answers `404` for a coach who can't be booked, and `DELETE` always works for a coach there is. Worded in `docs/requirements.md`, "Find a coach, 14 Dec 2026".
- Find a coach in the app, 16 Dec 2026 (slice 11, piece 8; Recommended: Claude's choice): the sport is a row of buttons, not a box to type in, and each filter asks again at once; the area picked last is kept on the phone and a link's filters win over it; Home's "Find a coach" shows only to someone with no coach at all, a cancelled lesson, a waiting list or a coach's student list counting as a coach; "Your favourites" changes on the next opening or pull, not at once after a heart; a coach's login sees the list, not a refusal; hicoach.app's Home is unchanged. Worded in `docs/requirements.md`, "Find a coach, 14 Dec 2026".
- The "Report" button, 12 Dec 2026: Joshua asked for the lesson's "Disagree" button to say "Report". It does, for Lisa on the lesson's page and for Daniel in the coach app, since both read one label. Claude's choices on top: the page it opens is titled "Report a problem with this lesson" (it was "Disagree about this lesson"), and what is sent keeps the name "Disagreement" on the lesson and in the admin panel, with sentences like "Lisa disagrees about this lesson", because the word there says what it is rather than which button to press. Changing those too is a few lines.

- "Sign in" on hicoach.app, 12 Dec 2026: clicking the word opens a page of its own, `/sign-in`, with two rows, Coach and Student or parent; the menu that opens under the word on a computer stays. Until v2 opens, "Student or parent" leads to the test site's sign-in, as "Coach" already leads to the test coach app. The other choice was to keep students away from the test site until launch and send them to "Get the app"; say so and it is a one-line change.
  - Its words, 12 Dec 2026, after Joshua read the first version ("Who are you?" sounded "fierce and unfriendly"; he asked for "Are you..." and for lines that say what each side cares about): the question is "Are you a…", then Coach, "Manage your lessons, get paid and get found by new students.", and Student or parent, "Find the right coach, manage your child's lessons and earn card points when you pay." Claude's choices inside his words: "lessons" where he said classes (the brand's one name for a booked hour), "get found by new students" for getting more students (the brand doesn't promise results), and "the right coach" for "perfect" (specific over hype).
- The move from v1, 12 Dec 2026: Joshua's own answers, then what Claude chose. Each question has its line in `docs/migration/v1-findings.md`, section 9.
  - Joshua: "V1 shouldn't be touched. I don't care about V1. All edits and improvements will be done on v2". v1 is not changed: not its live system and not its code. Work goes into v2. The rehearsal copy is made from a snapshot and changes nothing on v1.
  - Joshua: "The name of the git hub secret is SAMPLE_COACH_PASSWORD". That is the GitHub secret that holds the test site's sample password.
  - 9.1, Joshua: "For question one regarding the reviews, favorites, and promo codes and payment history, I want you to build them for version two. But I don't think there's a need for payment history because we already have the lesson history which shows all the payment records." Decided: reviews, favourites and promo codes are built in v2 (slice 11) and v1's are imported once their tables exist. v1's payment history is not imported. Each moved lesson carries its price and whether it was paid, so the lesson history reads right.
  - 9.2, Joshua: "For question two, this is correct, but if the student books the weekly lesson with no credit and using credit card, then it will show that they are using credit card to pay for all those four lessons. However, if they later purchase a package, those lessons should reflect that they are using credits for the purchase." Decided: up to 4 weeks are reserved, as v2 does. And a new rule for v2, built 12 Dec 2026: once a payer buys a package, their lessons already booked on a card show that they use the credit, and use it (spec, "Charging and credits", point 6).
  - For that new rule, what Joshua did not say (Recommended: Claude's choice, 12 Dec 2026): the credit is reserved for those lessons at once, the soonest lesson first; the card hold for a lesson the credit now covers is let go, or never placed; it applies to any credit that arrives (weather, a waiver, a refund, a staff decision); requests still waiting take it too; a late cancellation then uses that credit like any reserved credit.
  - For the same rule (Recommended: Claude's choice, 12 Dec 2026): when the new credit covers only part of a lesson, the credit pays that part and the card is held for the rest, as for a lesson booked with part credit.
  - Chosen while building it (each is Recommended: Claude's choice, 12 Dec 2026, for Joshua to change):
    - A lesson that already has a hold for the full price, and that credit now covers in part, keeps that hold. Only the card's part is taken when the lesson ends, and the rest goes back to the card. The other choice was a new, smaller hold, which the bank could decline when the lesson already had a good one. The coach's lesson says what is taken from the hold. So does the student's page for a request still waiting for the coach.
    - Credit that comes free again goes to the next booked lesson too: a free cancellation, a request the coach declines, a lesson made shorter. Without this the next lesson would still use it at its end, and until then show the card.
    - A lesson link still waiting for the student takes no credit until the student confirms it. It is not booked yet.
    - A lesson whose end has passed when the credit arrives is left to its charge, which uses the credit once. The two steps never work on the same lesson.
    - Nothing is reserved while the payer's account, or the coach's, is switched off.
    - A package that renews by itself counts this credit as booked, with no special rule. A buyer with 1 hour or less left after the lessons already booked is told at once that it will renew. When the booked lessons need more than the package holds, it renews at once, and again while the newest package is all taken, so never more than one package beyond what the lessons need. Example: Lisa has four weekly 1-hour lessons booked on her card and buys a 5-hour package for S$375. The four lessons take 4 hours and she is told it will renew. When the fifth weekly lesson is booked it takes the last hour, and S$375 is charged again. With twelve lessons booked instead, the card is charged S$375 three times within about a minute (her purchase and two renewals): 15 hours bought, 12 taken, 3 left.
    - Credit a coach or staff gave (a waiver, a refund of credit, a decision) can't be taken back once a booked lesson has reserved it, which now happens at once when a lesson is booked on a card. This is the rule that was there, "never below what lessons have taken"; it just applies sooner.
    - A renewal still pays what the student owes for lessons that ended first, then the lessons already booked.
    - The lesson page on hicoach.app says how a coming lesson is paid in its "Price" row, as the app does: "1 h of credit", or "30 min of credit, S$40". Before, it said only the price.
    - A lesson that ended a moment ago and is not charged yet says "30 min of credit reserved, S$40 not charged yet" in the lesson history.
    - Staff extending credit runs the same step, though it can only matter for lessons booked before 12 Dec: credit that has expired can't be extended, so extended credit was already reserved by everything booked since.
  - Recommended: Claude's choice, 12 Dec 2026. 9.4 is not what its recommendation puts first: the recommendation names two options, `package` and a new value, and Claude chose the second. Imported credit carries a new "where it came from" value, "moved from the old app". The others are each as its recommendation says: 9.3 past package purchases are kept as history only. 9.5 v2's rule, credit first. 9.6 a past weather cancellation is recorded under who cancelled, with "weather" in the note. 9.7 every imported weekly lesson starts at zero failed holds. 9.8 a weekly lesson the coach never accepted is moved if later weeks were taught, otherwise not. 9.9 a weekly lesson's time is the full slot. 9.10 a week v1 could not book is skipped. 9.11 the grace rule is built before the rehearsal. 9.13 the default card that is still switched on. 9.14 a moved person with no name is asked for one at first sign-in. 9.15 as the switched-off piece built it, with Joshua's "Charges should no longer be possible". 9.20 the intro video. 9.12 is built.
  - Left for Joshua, as one message with the counts from the rehearsal copy: 9.16, 9.17, 9.18 and 9.19. They are about real money and real people at the move, not improvements to v1.
- The rehearsal copy's AWS steps, decided by Joshua on 12 Dec 2026: Claude does them with the limited login. Claude asked: "Do you agree that, with the limited login, I may create and later delete a temporary copy of the v1 database, one small helper machine with its firewall group, and one temporary storage bucket on your AWS account, all named or labelled "hicoach-rehearsal", at a cost of well under US$1 per copy, while v1's own database, snapshots, settings and files stay untouched?" Joshua: "yes". Nothing else on AWS is Claude's to change, and nothing is done until the login exists and its two values are in the Claude environment "HiCoach Testing".
- The rehearsal copy's set-up, 12 Dec 2026 (each is Recommended: Claude's choice, for Joshua to change; the reasons are in `docs/deploy/rehearsal.md`):
  - The rehearsal site has no way out to the internet, on top of having no keys.
  - The backup file is locked on AWS with a key whose private half never leaves Google Secret Manager. It is opened only in the memory of Joshua's Cloud Shell while it is loaded.
  - The database machine runs PostgreSQL 17. The AWS steps stop if v1's is newer.
  - No import is run on a real copy before the step that replaces every email address and phone number is built.
- The rehearsal's contact scrub, 12 Dec 2026 (each is Recommended: Claude's choice, 12 Dec 2026, for Joshua to change; the details are in `docs/deploy/rehearsal.md`, "The import replaces every contact"):
  - The import does the replacing itself, in the same step that writes the rows, and not as a second command afterwards. The plan said "straight after each import". This way the rehearsal v2 never holds a real address, and nobody has to remember a second command.
  - It has no command of its own. It runs only where the site names its own database in a setting only the rehearsal site has, and it refuses the test site, any place where payments are live and a database with no import. On a deployed site it also refuses any database not named exactly `v2_rehearsal`, whatever the settings say, and a database with "rehearsal" in its name is never imported into without the replacing. So the rehearsal's database must keep that exact name. It runs once, as the last step of an import into an empty v2, and refuses to run on its own. The cost: contacts can't be replaced again later without importing again, which every rehearsal does anyway.
  - A made-up address is `user-`, the row's id and `@rehearsal.invalid`. It holds nothing of the real address.
  - The keep list takes at most 5 whole addresses. A kept login keeps its email, name and WhatsApp number. Its saved card, bank account and calendar connection are replaced like everyone's.
  - More than email and phone is replaced, for everyone: the references that would let v2 hold a person's saved card, send a payout to a coach's bank account or open a person's Google Calendar. Left as they are: the ids Google and Apple give at sign-in, and the records of past payments.
  - A login whose name the import made from the start of its email gets the start of its made-up address as its name.
  - What people typed (chat messages, notes, names) is left, and so are street addresses, birth years and photos. v2 never sends to anything inside typed text.

- Declining a lesson the coach sent, 12 Dec 2026: each choice is marked "Recommended: Claude's choice, 12 Dec 2026" in the spec under "A lesson the coach sends, 11 Dec 2026".
  - Whoever may accept the link may decline it, including anyone signed in for a new student's link nobody has claimed.
  - The question "Decline this lesson?" is a page of its own on hicoach.app, as cancelling a lesson is, with "Decline" and "Keep it".
  - After declining, the page says "You declined this lesson" with "Message Daniel"; the coach sees "Lisa declined this lesson", anyone else "This link has closed".
  - The coach's notice: "Lisa declined the lesson on Wed 16 Dec, 5:00 pm." The chat's lesson card says "Declined".
  - A declined link counts as answered in the admin panel's response times, and not as a lesson the coach lost.
  - Other "confirm" words on the link page now say "accept".
  - Accepting through the app's API is built on the server, 16 Dec; the app's screens for it come next, and until then the app opens the link on hicoach.app.

- The weekly request's page in the app, 12 Dec 2026: it is the lesson page's screen, with only "Take back request". Each choice is marked "Recommended: Claude's choice, 12 Dec 2026" in the spec under "The phone app's weekly request page".
  - Its address in the app is `/my/requests/:id`, beside a lesson's `/my/lessons/:id`.
  - Taking it back is one tap with no "Are you sure?", as taking back a lesson request is today.
  - When it can't load, or isn't this person's, the page says "Couldn't load this request." with "Try again", as a lesson's page says "Couldn't load this lesson."
  - After sending a booking that made only weekly requests, the app opens Lessons and then the first request's page. With lessons in it too, it opens Lessons only, as before.
- The weekly request's page for the app, 12 Dec 2026: where the spec is silent (the page is laid out like a lesson's page and says the same words as hicoach.app; a request that became a group class is "not found" in the app, as a lesson that did), Claude chose; each is marked "Recommended: Claude's choice, 12 Dec 2026" in the spec under "The phone app's booking screens".
- The app's booking screens, 12 Dec 2026: where the spec and the drawings are silent (who it's for and the repeat switch on the details step, the 4 weeks of days in rows of seven, three starts to a row, greyed starts for overlaps and the most allowed, the rows opening in place, "A new child" as a word, the first sport picked to start with, the price that can't load holding the send button, after sending opening Lessons then the lesson, a card or a bank approval opening hicoach.app at once; for the custom time, the Day, Starts and Ends rows opening a list from the bottom, a change that can't be checked holding "Next" with "Try again", a time gone when sending going back to the custom time, Back from the custom time keeping the starts picked), Claude chose; each is marked "Recommended: Claude's choice" in the spec under "Simpler booking screens".
- The app's booking API, 12 Dec 2026: where the spec is silent (the same request sent twice is answered as the first, a card is added on hicoach.app until the app's card screens, the heading of several lessons, and the weekly question for several times), Claude chose; each is marked "Recommended: Claude's choice, 12 Dec 2026" in the spec under "Simpler booking screens".

- The booking page's money line, 12 Dec 2026: where the spec is silent (several lessons added up, credit paying for the earliest first, weekly saying only the cancelling, a class naming the most a place costs, the line before a start is picked), Claude chose; each is marked "Recommended: Claude's choice, 12 Dec 2026" in the spec under "Simpler booking screens".
- Custom time, 12 Dec 2026: where the spec is silent (one lesson, never weekly; the "isn't free" sentence names the time picked; its own page on hicoach.app; any 15 minutes of the day; the switch under "Lesson rules"), Claude chose; each is marked "Recommended: Claude's choice, 12 Dec 2026" in the spec under "A custom time".
- Booking by length, 12 Dec 2026: where the spec is silent (what is crossed out, an "Afternoon" heading, the price line, the row of days, the extra start after travel only with travel time), Claude chose; each is marked "Recommended: Claude's choice, 12 Dec 2026" in the spec under "The length of a booked lesson" and "Simpler booking screens".
- 12 Dec 2026: the import loads into a v2 that holds no import yet and refuses to load a second time; to import again, v2's database is emptied first. It never updates or deletes a row in v2.
- 12 Dec 2026: the import is a dry run unless it is told to write. The dry run does the work and undoes it, so its counts are the real ones.
- 12 Dec 2026: where each v1 row went, or why it was left out, is kept in one table in v2 (`v1_imports`). v2 makes new ids; v1's ids are not reused.
- 12 Dec 2026: these v1 accounts are not moved by the import: deleted by the person; email never confirmed; v1 admins who have neither the coach nor the student role (an admin who also coaches or learns is moved, without the admin role); every `@hicoach.com` address, as HiCoach's own test accounts; no valid email.
- 12 Dec 2026: accounts an admin switched off in v1 were not moved at first, because v2 had no switched-off state. That has ended (12 Dec 2026): the state is built, and the import brings them in switched off, as recommendation 9.15 says.
- Accounts that are switched off, 12 Dec 2026 (each is marked "Recommended: Claude's choice, 12 Dec 2026" in the spec under "Accounts that are switched off"):
  - A switched-off account can't sign in any way, is signed out everywhere at its next request, and can't book or be booked. One rule decides, and "closed" goes through the same rule (closing an account was built 22 Dec 2026).
  - The person is told "This account has been switched off. Write to HiCoach if you think this is a mistake.", and only after the right password or a checked Google or Apple sign-in. No support address is named, because the app has none yet.
  - In the app the person is signed out and reads the sentence on the sign-in screen. The API answers an old sign-in with 401 and a sign-in attempt with 403, both with the code `account_switched_off`.
  - Switching off ends every sign-in for good: the app on every phone, and browsers on hicoach.app and the admin panel. Switched on again, the person signs in afresh. This replaces the first choice of the same day, which kept old sign-ins. The other choice was to keep them.
  - A switched-off coach's booking page answers "not found", by an older address too. A student can't confirm a lesson link, buy a package, join a class of theirs or change to paying monthly for one.
  - Credit with a switched-off coach stays visible on the student's Home, with its expiry date. The words "This coach isn't taking bookings on HiCoach right now." stand in place of "Book" and "Message". No credit rule changes.
  - Chat is closed both ways while one side is switched off. A coach can't send a message or card to a switched-off person, and a switched-off coach's chat page answers "not found". Earlier messages stay in the coach's list. Staff can still write.
  - A coach can't send a new lesson link or package link to a switched-off student or parent.
  - A coach can't accept an earlier booking request or weekly request from a person who is now switched off. Declining still works.
  - An "Add another parent" link from a person who is now switched off is closed, and its page says only that the link has ended.
  - A moved account that signs in with Google or Apple under another email (a kept v1 id) and is switched off is told the sentence at once, and no code is sent. The other choice was to send the code first and say it after the code.
  - Joshua decided on 12 Dec 2026 that a switched-off account must not be held or charged. How that is built is the next list.
  - Staff switch an account off with a reason and a confirm step, and on again, on the student page or the coach page of the admin panel. They can't switch off their own account. HiCoach tells nobody.
  - The import: a switched-off account that is also in a left-out group stays left out for that reason. One whose email v2 already has is left out and counted on its own, whether v2's login is open or switched off. Where a switched-off and an open account share an email apart from capital letters, the open one is moved.
  - When v1 kept no day for the switching off, the day of the import is used.
- No holds or charges for a switched-off account, 12 Dec 2026 (Joshua decided the rule; each line below is marked "Recommended: Claude's choice, 12 Dec 2026" in the spec under "Accounts that are switched off"):
  - Switching off cancels every lesson of the account that hasn't started, ends its weekly lessons, closes requests, lesson links and requests to move a lesson that were waiting, gives up its class places and stops its packages renewing. For a coach, the same on the coach's side.
  - Nothing is charged for any of it, inside the cancellation window too. Holds are let go, reserved credit goes back with its expiry, and there is no new credit, no penalty point and no strike against a weekly lesson.
  - The cancellation has its own reason, `account_switched_off`. The student and the coach read one line in every case: "HiCoach cancelled this lesson. Nothing is charged." It never says whose account was switched off. Staff read "Account switched off" in the admin panel. This replaces the first words, which named the account to the coach and said "the account" to the student, who could take it as their own.
  - The other side gets one notice in the app for each lesson and one for each weekly lesson. No email, WhatsApp or push.
  - A lesson already taught and not yet charged is not charged while the account is off. Staff see it on the "Account" section with its amount and have no "charge now" button. Switched on again, it is charged within 5 minutes by the usual rules.
  - The coach of such a lesson is paid when the student is charged, or sooner by HiCoach (next line).
  - Staff named to approve payouts can have HiCoach pay the coach for a lesson taught, a late cancellation or a class place that isn't charged while the account is off, from the "Account" section's list ("HiCoach pays Daniel"). It is the "HiCoach pays the coach" rule of the Unpaid page: the coach gets the usual earning now, the lesson is owed with the reason "account switched off", the student is told nothing while the account is off and owes it once it is on again, and what they pay is HiCoach's. The other choice was to make the coach wait for as long as the account stays off.
  - A hold that ran out while the account was off: when the money can't be taken from a hold, HiCoach asks Airwallex whether it is still there. If it is gone, the saved card is tried afresh, and a card that says no, or no card, leaves the lesson recorded as unpaid. The other choice was to ask only when an account is switched on again; asking at every failed charge also covers a lesson that waited on a no-show report.
  - A request to move a lesson that was waiting is closed as taken back, so it doesn't count as missed by the coach in staff's response times.
  - Someone on a class's waiting list whose account is switched off is taken off the list when their turn comes, told nothing, and the next in line gets the place.
  - The account is switched off first, on its own, and what it has booked is closed straight after, one lesson, weekly lesson, class place or class at a time. If something can't be closed, the account stays off, the rest is closed, the error log has it, HiCoach tries again every minute, and staff read "Some of its bookings couldn't be cancelled just now. HiCoach keeps trying; look again in a few minutes." with what is left on the "Account" section. No card is held or charged meanwhile. This replaces the all-or-nothing choice made earlier the same day and its "Try again" message. The other choice was to keep all or nothing; then one broken booking stops staff from switching off an account in a fraud case until a developer mends it.
  - No lesson of a switched-off account goes ahead: one that still can't be closed 24 hours before it starts is cancelled all the same, by writing its status and reason directly, then giving the reserved credit back and telling the other side. The other choice was to leave it booked and only report it; then the coach could teach a lesson that is never charged.
  - A lesson that breaks a newer rule (one moved from v1) is closed like any other.
  - What the switching off missed is closed by a check that runs every minute, inside the job that lapses requests, so it runs with payments off too and before a request can lapse as the coach's. The other choice was a job of its own every 5 minutes; the timer has no free minute for one (at most 3 jobs start together).
  - The code that holds, charges, renews a package or takes a month of a class refuses a switched-off account by itself, and reads the switch from the database each time. The jobs that hold and charge leave such a lesson alone; the every-minute check cancels it, not as a failed hold.
  - A late cancellation that is to be charged is taken up every 5 minutes until it is charged or recorded as unpaid, as long as it has a hold or payment that is open, a hold let go at or after the cancellation, or a hold lost close to the lesson. Nothing else about which late cancellations are charged changes here.
  - An account switched on again while its bookings are still being closed keeps what isn't closed yet and what it books from then on.
  - Credit that a lesson cancelled as a last resort couldn't give back at once is tried again every minute, whether the account is still off or not. The other choice was to give it back in the same step as the cancelling; then a lesson whose credit can't be given back would never be cancelled.
  - Before staff confirm, the "Account" section says in counts what switching off cancels.
  - Switching on again brings nothing back.
  - Payouts are not changed. A student is still charged for a lesson a coach taught before being switched off.
  - A month of a weekly class already paid is not refunded when the student is switched off, and the coach is still paid for its classes. The other choice was to send the rest of the month back to the card.
  - A group class that a switched-off student started is cancelled for everyone, as when that student leaves it.
  - A group class that ends with a switched-off student's place charges the others and waits for that place.
  - A package or a month of a class whose payment the bank approved after the account was switched off is not taken.
  - A student can't ask a switched-off coach to move a lesson or for another time for a skipped week, and a coach can't propose a new time to a switched-off student.
  - Lost lessons count these under a reason of their own for the coach, which reads "Cancelled by HiCoach".
  - The import leaves out the upcoming lessons and weekly lessons of an account it writes switched off, and counts them. The other choice was to bring them in already cancelled.
- 12 Dec 2026: when two live v1 accounts have the same email apart from capital letters, neither is moved until a person has settled it in v1.
- 12 Dec 2026: a v1 account whose email v2 already has (a staff member who signed in to v2 before the import and is also a v1 coach) is joined to that login and counted. Nothing on the login is changed; later pieces attach the coach profile, credit and lessons to it.
- 12 Dec 2026: the Google and Apple ids v1 holds are kept beside the login and not trusted. v2 checks every sign-in itself; a kept id only says which account a checked sign-in may belong to (9.12).
- Google and Apple for moved accounts, 12 Dec 2026 (each is marked "Recommended: Claude's choice (12 Dec 2026)" in the spec under "Google and Apple for accounts moved from v1"):
  - A moved account's old password stays valid after Google or Apple is linked. The other choice: drop the password of every moved account that has a Google or Apple id.
  - When the email differs, the person sees only a hint of where the code went ("t•••@o•••.example"), never the address. The other choice: show nothing of it.
  - An account whose email is one of Apple's private addresses is sent its code there. The other choice: refuse, and send the person to email and password.
  - Two moved accounts with the same kept id, or a kept id on an account that already has another Google or Apple account linked: refused, nobody signed in, no new account. The other choice: pick one, which would be a guess.
  - The email comes first: a sign-in whose email is a HiCoach account's is about that account, also when another account holds the kept id. The other choice: send a code to the account holding the kept id.
  - The code is tied to one sign-in by a sealed note that lasts 30 minutes. The other choice: send Google's or Apple's token again with the code.
  - The limits are forgotten password's (5 codes a day for one account, 20 asks and 30 tries an hour from one connection), counted apart from it. The other choice: one shared count.
  - Signing in sends no email by itself; the app or the page asks for the code straight after. The other choice: send the code as part of the sign-in.
  - Nobody is signed in without a code that was right in that same request. Once the Google or Apple account is linked, the waiting sign-in has ended: the right code sent a second time is refused, and Google or Apple signs the person in on its own. The other choice (sign in again on the second send) was built first and taken out after review, because a note left behind on another phone or computer then opened the account with any code.
  - On hicoach.app the waiting sign-in is dropped from the browser when the person goes Back, when another sign-in starts, when it has ended and on any sign-in. The other choice: keep it for its 30 minutes.
  - Should a kept id ever be wrong, the person new to HiCoach who holds that Google or Apple account is still refused, and is told in words to start with a different Google or Apple account. The other choice: let them make a new account from the code screen, which risks a moved person ending up in a new, empty account.
  - No email tells the person that Google or Apple was linked. The other choice: a second email, like the one after a password change.
  - The kept ids stay on the account after linking. The other choice: clear them.
- 12 Dec 2026: the app's Google password screen and its new code screen show Sign in when a browser hands them back without the sign-in they were opened for (Forward after Back, a window resize). Before, the Google password screen broke there. The other choice: leave that screen as it was, for its own change.
- 12 Dec 2026: no role is copied from v1. A moved login becomes a coach when its coach profile is imported and a student when its learner is. v1's admin role is never copied.
- 12 Dec 2026: a password is carried only when it is a bcrypt hash; anything else is dropped and counted.
- 12 Dec 2026: while the import runs, every record save, queued job, email, web request and live message in that process is refused. The checks sit in v2's own code and do nothing at any other time. They cover the import itself, not v2's job workers, which stay off until the go or no-go check has passed (plan, piece 13).
- 12 Dec 2026: the import's report and errors never quote a row, and the SQL log is off during a run.
- Forgotten password, 12 Dec 2026 (each is marked "Recommended: Claude's choice, 12 Dec 2026" in the spec under "Forgotten password"):
  - After the new password is set, the person is signed in; they are not sent back to sign in.
  - The code is 8 digits (6 would let someone guessing against every account at once get into one about every 20 days), lasts 15 minutes, works once, and a new one replaces the one before. The fifth wrong try burns it.
  - Limits: 5 codes a day for one email, 20 asks and 30 tries an hour from one connection, counted across the app and hicoach.app together. An IPv6 /64 is one connection.
  - Anyone who knows a person's email can use up that person's 5 codes for the day. This is kept: a way to unlock it that only an account's owner could use would show which emails have accounts.
  - An account made with Google or Apple is sent nothing and can't be given a password this way.
  - The new password is at least 8 characters and at most 72 bytes. A password set before, or moved from v1, keeps working as it is.
  - Setting a new password signs the account out everywhere else, on hicoach.app too. For hicoach.app this is new: its sign-in now ends when the password changes.
  - Asking and trying look the same for every email. For that, an address that was asked about is kept for 15 minutes, also when it has no account. Rows that ran out are deleted once a day.
  - After a reset the account's address gets a second email, "Your HiCoach password was changed". It names no support address, because no HiCoach email has one yet; it tells the person to set a new password with "Forgot password?" if it wasn't them.
  - The code's email says "HiCoach will never ask you for this code".
- 12 Dec 2026: the app's screen for a lesson the coach sends (spec, "A lesson the coach sends"; each is Recommended: Claude's choice).
  - Accept opens the lesson's page on hicoach.app for now, because accepting can need a card, which the app gets with A5. "Message Daniel" opens the chat on hicoach.app until the app has its own (A8).
  - The decline question uses hicoach.app's words ("You can't undo this. Nothing is charged, and Daniel is told.", "Decline", "Keep it"), not the drawing's "Go back", and its Decline button is the app's red outline, as on the cancel sheet, not the drawing's filled red.
  - No "Waiting for you" chip at the top of the screen, though the drawing has one: the question "Accept this lesson?" already says it.
  - The screen shows every row the server sends (When, Length and For as well as the drawing's Place, Court and Price).
  - A decline sent twice by the same person (a double tap, a lost answer) answers "declined" both times in the app. The coach is told once. hicoach.app still says "This link has closed" on a second press.
- 12 Dec 2026: a group class's page in the student app (spec, "Group classes", "The app's class page"; each is Recommended: Claude's choice).
  - There is no drawing of a group class for the student app. The page shows what hicoach.app's class page shows, in its words, and its screen will follow the look of a lesson's page in the app.
  - It opens from the class's card on Home and Lessons, for the family with a place in it or in its line. Joining, the waiting list's form, "Bring a friend" and approving a payment with the bank open hicoach.app until the app has the card (A5).
  - Paying monthly is never shown or offered in the app, since it is dropped. A learner who still pays monthly cancels on hicoach.app until monthly payments are taken out.
  - Cancelling a place or leaving the line sent twice (a double tap, a lost answer) answers as the first time. Nothing more is charged and Daniel is told once.
  - "Message Daniel" is on the page, though hicoach.app's class page has no such button.
- 12 Dec 2026: NEA's forecast on lesson cards in place of OpenWeather's percentage (spec, "Weather on the lesson card", top of the section; each is Recommended: Claude's choice).
  - A lesson starting within NEA's 2-hour forecast period gets its area's words; any other gets its region's 24-hour forecast for the parts of the day it touches. Once a lesson is under way, the present time counts instead of the start.
  - The card shows NEA's own words when they mean rain (rain, showers, drizzle or thundery), else "No rain forecast"; the lesson's page says "NEA's forecast: thundery showers" or "NEA's forecast: no rain".
  - Across several parts of the day the wettest words win: thundery or heavy, then showers, rain or moderate, then light, passing or drizzle, the earliest among equals. "Light showers" counts as light.
  - A 2-hour forecast is not shown once its period has ended or an hour after it was read; a 24-hour forecast 6 hours after it was read.
  - The 2-hour forecast is read every 15 minutes and the 24-hour one every 30, while a lesson or class with a picked place is within 24 hours. A card starts the reading early when either is overdue.
  - The credit line reads "Weather data: NEA", and its sheet names NEA's 2-hour forecast, 24-hour forecast and rainfall datasets, with the licence link.
  - The job still gets a cleared place position back from Google, which it used to do only before asking OpenWeather, so the rain check doesn't stop 30 days after a place was picked.
- 12 Dec 2026: the student's chat in the app, the server (spec, "Chat, 8 Dec 2026", "The student's chat in the app"; each is Recommended: Claude's choice).
  - The app's chat says what hicoach.app's chat page says, through the same rules, and is opened by the coach's address, so "Message Daniel" works before there is a chat.
  - The Messages list labels the last line from the person's side ("You: ...", "HiCoach: ..."), and gives all of a person's chats at once, without pages.
  - The unread number is on Home too, as on the coach's Home.
  - A chat with a coach whose account is switched off is left out of the list and of the unread number, as hicoach.app doesn't find that chat. The other choice: list it, with a line that the coach is away.
  - Without a WhatsApp number the person reads the chat in the app and writes, reports and blocks on hicoach.app, which asks for the number. The other choice: let the app report and block without a number, which hicoach.app doesn't.
  - A coach opening their own chat address in the student side gets "not found", as on their own booking page there.
  - The open chat screen gets 120 requests a minute of its own, as hicoach.app's open chat page has.
  - "unread" is no longer allowed as a booking page address.
- 12 Dec 2026: the student's chat screens in the app (spec, "Chat, 8 Dec 2026", "The student's chat screens in the app"; each is Recommended: Claude's choice).
  - "Message" opens the app's chat from Home's coach card (beside Book, as drawn), a lesson's page and a weekly request's page (first in the row of actions, as drawn), and "Message Daniel" from a lesson the coach sent and a class's page. A coach who can't be booked has no Message on Home, as their chat isn't found.
  - With no chats, Messages says "No messages yet" and "To write to a coach, tap Message on one of your lessons or on their card on Home."
  - "Report or block" is at the top of the chat, as drawn, not under the messages as on hicoach.app, once there is a chat.
  - "Send a photo or video on WhatsApp" is a line under the box to write in, not the drawing's "+" button.
  - Without a WhatsApp number the API's line shows in place of the box, with "Add your number on hicoach.app".
  - The chat is marked read when it opens and when the coach's or HiCoach's message arrives while it is open; the tab shows the server's number.
  - While the live connection can't be made, the open chat asks every 20 seconds, as hicoach.app does. The coach app is unchanged.
  - A message refused because the chat changed meanwhile keeps what was typed, says the server's sentence and reads the chat again.
  - "Confirm" and "See the lesson" open the app's screen for the lesson link when the card has its code, else hicoach.app; "Open booking page" opens the app's booking screen.
  - A chat that can't be opened says the server's sentence with "Try again".
- 12 Dec 2026: the app's Account tab and "Your children", the server (piece A9, 1; spec, "Parents and children", "The app's Account tab and Your children"; each is Recommended: Claude's choice).
  - A9 is five pieces: Account and children on the server; their screens, with changing the WhatsApp number; holidays; another time for a skipped week; Google Calendar.
  - "Your children" in the app uses hicoach.app's rules and words. Its labels moved from hicoach.app's view into its service. Each change answers with hicoach.app's notice and the whole screen.
  - Joining as a parent stays on hicoach.app, where the link is opened, so the app's API has no answer for a used or ended link.
  - The Account tab's lines: the children's names on one line; the next holiday's dates or "No holidays set." (the drawing leaves it empty); "Connected to" the Google account, "Access lost. Connect again" or "Not connected", with no row while Google Calendar is switched off; the WhatsApp number as shown.
  - Holidays and Google Calendar open hicoach.app's pages until their own pieces.
- 12 Dec 2026: the app's Account tab and "Your children", the screens (piece A9, 2; spec, "The app's Account tab and Your children", "Their screens in the app"; each is Recommended: Claude's choice).
  - "Your children" is its own screen. Each child's name and birth year are changed in place with "Save", as on hicoach.app, with no separate Edit step.
  - Removing a child or another parent asks first in a sheet: "Remove Ethan?", the API's label as the button, and "Keep it".
  - Notices show in the bar at the bottom; a refusal shows under the child, or under "Add a child". The app checks nothing itself.
  - The open link has "Copy" ("Link copied") and "Send on WhatsApp", as the coach's share sheet.
  - The WhatsApp row opens the app's existing number screen and comes back to Account with the new number; with no number it says "Add your number".
  - The coach row and "Sign out" stay while the rows load or fail. Account isn't read again on coming back from hicoach.app; pulling down reads it.
- 12 Dec 2026: holidays for the app, the server (piece A9, 3; spec, "Student holidays in the app's API"; each is Recommended: Claude's choice).
  - The app's Holidays screen uses hicoach.app's rules and words; each change answers with hicoach.app's notice and the whole screen. One preview serves removing and changing the dates, as in the coach's API.
  - Sent twice: a second set is refused ("Chloe already has a holiday in those dates.") and nothing is cancelled, charged or told twice; a second change to the same dates changes nothing; a second remove finds no holiday.
  - Someone in "Who is away?" who isn't the login or its child is "not found"; a missing or empty day gets the dates sentence, as on hicoach.app.
  - No "too long" refusal: a holiday has no maximum (Decided), and more than a month shows the warning.
  - The Account row says which address the app's screen reads, and keeps hicoach.app's address until the screens ship.
- 12 Dec 2026: another time for a skipped week for the app, the server (piece A9, 4; spec, "Another time for a skipped week in the app's API"; each is Recommended: Claude's choice).
  - The app's screen is hicoach.app's page in its words, with the times in the move sheet's shape and the suggestions as a day of their own, "Suggested", before the others.
  - The screen also gives the most times that can be ticked (the coach's limit, else 12), so the app stops at it.
  - A week of the family's that can't have another time any more is refused as `week_not_open`, for the screen and for asking; only another family's week is "not found" (hicoach.app says "not found" for both).
  - Sent twice: the second is refused as `week_not_open` and nothing is booked, held, reserved or told twice. Booking instead answers a repeat the same as the first; that needs a change to `SkippedWeeks::Ask`, which was left as it is.
  - When the bank wants to approve the hold, the answer is the booking endpoint's: the lesson and hicoach.app's approval page, which the app opens as its own approval screen since piece A5.
  - The skipped-week card on Home and Lessons gets `api_path`, the app's screen. It had no hicoach.app address in the app before, so none is kept.
- 12 Dec 2026: another time for a skipped week for the app, the screen (piece A9, 4; spec, "Another time for a skipped week in the app's API"; each is Recommended: Claude's choice).
  - The skipped-week card on Lessons opens the app's own screen (`/my/weeks/:id`); it opened nothing before. Home's API lists no skipped weeks, so only Lessons has the card.
  - The screen looks like the one for moving a lesson and uses its time buttons. When the coach takes one time only, picking another time replaces the one picked, as on the move screen, instead of round buttons.
  - Once as many times are ticked as the coach takes, the other times are greyed until one is unticked. The app adds no words of its own.
  - A time in "Suggested" and on its own day shows as picked in both places and is sent once.
  - A refusal about the times shows under the times, one about the note under the note, the rest above the button; the screen scrolls to it. What was ticked and typed stays; after "No longer free" the times are read again and only the ones gone are unticked.
  - "Can't be picked for that week any more", on opening or on asking (also a second ask after one that worked), shows the server's sentence at the bottom of the screen and goes back to Lessons, read again, as a lesson that is gone does.
  - After asking: the server's notice at the bottom of the screen, then the request's lesson page over Lessons; when the bank wants to approve the hold, its page on hicoach.app opens, as after booking. With no card saved (or a payment owed), hicoach.app's card page opens and comes back to the week.
  - With no free time, "Message Daniel" is the main button and opens the app's chat with the coach.
- 12 Dec 2026: the student's Google Calendar for the app, the server (piece A9, 5; spec, "The student's Google Calendar in the app's API"; each is Recommended: Claude's choice).
  - The app's screen is hicoach.app's page in its words, as one of its three parts: connected with Disconnect (also while connecting is switched off), the connect button, or the switched-off lines.
  - "See your lessons" opens the app's own Lessons tab.
  - The app sends the result it was opened with, and the server says it in hicoach.app's words.
  - From the phone, a student comes back into the app at the student's own Google Calendar screen, a coach at the coach's, decided when they ask to connect; Google's return keeps every check it made.
  - Disconnecting answers with hicoach.app's notice and the screen; sent twice, the same answer and nothing changes.
  - A coach's login on the student's screen has its own one connection, as on hicoach.app; a student's login on the coach's endpoints is refused, as before.
  - The Account row says which address the app's screen reads, and keeps hicoach.app's address for older app builds.
- 12 Dec 2026: the student's Google Calendar for the app, the screen (piece A9, 5; spec, "The app's Google Calendar screen"; each is Recommended: Claude's choice).
  - The Account row opens the app's own screen (`/my/account/calendar`), no longer hicoach.app.
  - It looks like the other screens under Account: the dark band with the title and intro, the connected account and Disconnect in Paper boxes, the switched-off lines as the app's empty card.
  - The result from Google's return is a box at the top, Emerald for connected and amber for the others; the connected line goes once the person disconnects there.
  - Disconnect asks first in a sheet ("Disconnect Google Calendar?", the server's line, the red Disconnect and "Keep it"); hicoach.app disconnects at once.
  - After disconnecting, the server's notice in the bar at the bottom, the screen redrawn from the answer, and the Account line read again.
  - Connecting opens Google's page as the coach's screen does: the phone's own browser from the phone app, the same tab in the browser build (which ends on hicoach.app's page).
  - A refusal shows in red under the button pressed; a phone that can't open Google's page gets "Google's page couldn't be opened.", the app's own words.
  - From outside the app, `com.app.hicoach://app/my/account/calendar?calendar=RESULT` opens the student's screen for the student side, with only the five results the server sends; the coach side goes to its Home; other addresses are unchanged. One that comes while the app signs back in opens once it has.
- 12 Dec 2026: a student's weather report for the app, the server (piece A10, 1; spec, "A student's weather report in the app's API"; each is Recommended: Claude's choice).
  - A10 is three pairs, each a server piece then its screen: weather, "My coach didn't show up", and Disagree with photos and PDFs.
  - The app's screen is hicoach.app's "Report weather" page in its words, with the top of the lesson's screen so the app can say which lesson it is.
  - The lesson's screen gives "Report weather" with the screen's address while hicoach.app shows the button, apart from the other buttons, which keep their shape; the lines after a report are the ones the lesson already had.
  - Reporting answers with hicoach.app's notice and the lesson's screen.
  - A lesson of the family's that can't be reported now is refused with the report's sentence (hicoach.app goes back to the lesson instead); another family's lesson and a coach's login are "not found".
  - Sent twice, the second is refused in the same words, and nothing is reported, told or credited twice.
  - A time that isn't offered, isn't text or can't be read gets the "Pick one of the times shown." sentence; NUL characters are taken out first, on hicoach.app too.
- 13 Dec 2026: a student's weather report in the app, the screen (piece A10, 1; spec, "The app's weather report screen"; each is Recommended: Claude's choice).
  - "Report weather" is one of the lesson's action tiles, after Move and before Cancel, with the coach app's weather cloud; it opens the app's own screen (`/my/lessons/:id/weather`).
  - The screen looks like the move and skipped-week screens: the dark band with the question, the lesson's time, the coach and whose lesson it is; the intro lines; the times; the server's button with the back label under it.
  - The times are a one-choice list with round buttons, as on the coach's weather sheet; nothing is picked at first and the button is greyed until a time is. Before the start the button works at once.
  - After reporting: back on the lesson's page with the server's notice in its green box and the lesson's lines as they now stand, as after asking to move; Home and Lessons read again.
  - "Pick one of the times shown." and other failures show in red under the times, which are read again, keeping the time picked while it is offered; the screen scrolls to it, at once with less motion.
  - "Can't be reported any more", on opening or on reporting (also a retry after a lost answer), shows the server's sentence with the way back to the lesson, which is read again; on opening the app writes the back button's words itself ("Back to the lesson"), as the refusal carries none.
  - A lesson that is gone shows the server's sentence at the bottom and goes back to Lessons, as on the lesson's page.
- 13 Dec 2026: "My coach didn't show up" for the app, the server (piece A10, 2; spec, "A student's no-show report in the app's API"; each is Recommended: Claude's choice).
  - The app's screen is hicoach.app's no-show page in its words ("Daniel didn't show up?", what happens, "Yes, report it"), with the top of the lesson's screen; its address is `.../no_show`, written as the API's other addresses are.
  - The lesson's screen gives "My coach didn't show up" and the take-back button ("Daniel is here now", "Daniel did come") each with its address while hicoach.app shows them, apart from the other buttons, which keep their shape; the lines after a report are the ones the lesson already had.
  - Reporting and taking back answer with hicoach.app's notice and the lesson's screen.
  - A lesson that can't be reported now is refused with the report's sentence (`not_reportable`); nothing to take back is refused with the take-back's (`not_waiting`); both codes already existed. Another family's lesson, a class made from the booking and a coach's login are "not found".
  - Sent twice, a report or a take-back is refused the second time in the same words, and nothing is reported, taken back or told twice.
- 13 Dec 2026: "My coach didn't show up" in the app, the screen (piece A10, 2; spec, "The app's no-show screen"; each is Recommended: Claude's choice).
  - "My coach didn't show up" is one of the lesson's action tiles, after Report weather and before Cancel, with the coach app's crossed-out person; it opens the app's own screen (`/my/lessons/:id/no_show`).
  - The take-back button sits under the line that says the report waits, outlined like "Take back request", and takes the report back at once, with no question first; the lesson's page then shows the server's notice and the lesson as it now stands.
  - "Nothing to take back" (`not_waiting`) shows the server's sentence on the lesson's page, which is read again.
  - The screen is laid out as the weather screen, sharing its code: the band with the question, the time, the coach and whose lesson it is; the intro lines; the green button with the back label under it, working at once.
  - After reporting: back on the lesson's page with the server's notice, the waiting line and the take-back button; Home and Lessons read again.
  - Other failures show in red above the button in the bottom bar, seen without scrolling even with large text, so nothing moves; the weather screen keeps saying its own under the times.
  - "Can't be reported", on opening or on reporting (also a retry after a lost answer), shows the server's sentence with the way back, and the lesson is read again, as for weather; a lesson gone, loading and a failed read as on the weather screen.
- 13 Dec 2026: Report (a disagreement) with photos and PDFs for the app, the server (piece A10, 3; spec, "A student's report (disagreement) in the app's API"; each is Recommended: Claude's choice).
  - The app's screen is hicoach.app's Report page and its page for adding files in one, in their words, with the top of the lesson's screen; its parts are shaped as the coach's lesson details has them; its address is `.../disagreement`.
  - The lesson's screen gives "Report" ("Send your side" when Daniel wrote first) and "Add photos or PDFs", each with the screen's address while hicoach.app offers them, and what was written as hicoach.app's lesson page shows it, apart from the other buttons and lines, which keep their shape.
  - Sending and adding files answer with hicoach.app's notice and the lesson's screen.
  - Files go as on the coach's endpoints (an upload link, sent with the words or added after, a 5-minute link to open one); only the family, Daniel and staff can open one, anyone else gets "not found".
  - The screen opens while the family can write or once someone has written; otherwise it is refused with `cant_disagree`, as is sending when it can't be sent.
  - Sent twice, the second is refused with `cant_disagree`, also when it names the same files; the same files added twice get `media_missing`, as on the coach's endpoint; nothing is written, added or told twice.
  - No new error code: the coach's codes are used, and NUL characters are taken out of the words first, on hicoach.app too.
- 13 Dec 2026: Report (a disagreement) with photos and PDFs in the app, the screen (piece A10, 3; spec, "The app's Report screen"; each is Recommended: Claude's choice).
  - "Report" is one of the lesson's action tiles while nothing is written, after "My coach didn't show up" and before Cancel, with the coach app's flag; it opens the app's own screen (`/my/lessons/:id/disagreement`).
  - Once written, the lesson shows the coach's lesson's box (title, where it stands, each side's words and files, HiCoach's decision last; amber while the family is asked), under the lesson's lines; "Send your side" is a green button under it, "Add photos or PDFs" an outlined one, both opening the screen.
  - A file opens when tapped through a fresh 5-minute link from its `api_path`, as on the coach's lesson.
  - The screen shares the weather and no-show screens' layout: the band, then Daniel's words first when he wrote first, the form (lines, "What happened?", the files), or what the family wrote with more files to add; "Send" and the back label at the bottom, the back label alone when nothing more can be sent.
  - The files are the coach's form's, reused: "Add a photo", "Add a PDF" and "Remove" are its words, the only ones not the server's.
  - Each file goes to the bucket when picked; "Send" names those that arrived and waits while one uploads; a file that fails says so and is never named.
  - "Send" works with nothing typed, and the server's sentence shows under the field; adding files later, "Send" waits for a file.
  - After sending: back on the lesson with the server's notice and what was written; Home and Lessons read again.
  - The words' refusal shows under the field, the files' under the files (scrolled to, at once with less motion); anything else, no file storage included, above "Send" with the words kept.
  - "Nothing can be sent" (`cant_disagree`, also a retry after a lost answer, and `cant_add_files`) shows the server's sentence with the way back, and the lesson is read again.
  - The report screens now build everything at once, so a refusal beside the field can be scrolled to with large text; the weather and no-show screens are unchanged to look at.
  - A lesson opened from "Waiting for you" no longer says "Answer on hicoach.app for now."
- 12 Dec 2026: the student pages' look, piece 1 (the tabs, Home, Lessons, Messages, Account). Each is Recommended: Claude's choice, where the drawings and the spec did not settle it.
  - The tabs sit at the bottom below 720px wide and beside the logo from 720px. "Signed in as" shows from 960px; on a phone, signing out is on Account.
  - On a page under a tab (a lesson, a chat, Your children) its tab stays marked and the page has a back link to the tab. Only the tab's own address is marked as the current page for screen readers.
  - The student pages on hicoach.app word a lesson card as the app does (decided for Joshua by the coordinator, 12 Dec 2026): "Tennis with Daniel", then "Chloe" and the place on their own lines, on Home and on Lessons alike, from one service (`Student::App::Cards`). Home's own sentences about what is asked or waited for stay, and so does the skipped week's ("No lesson: Daniel is away. Pick another time by Sat 23 Jan."). A skipped week's time block says "No lesson" in place of the length, as in the app. The History list keeps its own words for now.
  - From 960px Home has two columns: what is coming on the left, the coach cards on the right. The band holds "Hi Lisa" on the left and the next lesson on the right.
  - A time block shows the day, the time and the length. A line under the title is shown only when it says more than the block (a weekly series, a request's other times).
  - The History view stays at /home/history; /lessons is Coming up. Both are under the Lessons tab, with a switch between them.
  - Account has no "Your card" row and no coaching row, as the drawing has none and the web has no coaching page. The WhatsApp row shows the number but opens nothing, as there is no page to change it yet. Signing out from Account comes back to /home.
  - New words: Lessons with nothing booked, "Nothing coming up" and "To book a lesson, open your coach's link."; Messages with no chat, "No messages yet" and "To write to a coach, choose Message on their card on Home or on one of your lessons."; Home for someone new, "No lessons yet" and "Open the link your coach sent you, or ask them for their HiCoach booking page."
  - "messages" can't be a coach's booking address, like "lessons" and "account".
  - Waiting for an answer from the student is amber, as the app's Lessons drawing has it. The three amber colours in `docs/brand.md` are now in `brand.css` too.
- 12 Dec 2026: the student pages' look, piece 2 (a lesson's page and the pages under it, the History rows). Each is Recommended: Claude's choice, where the drawings and the spec did not settle it.
  - A lesson's page is the app's lesson screen: an Ink band with the way back, the status chip, the day and time as the heading, then the coach's photo with "Tennis with Daniel" and "Chloe, 1 h". The rows under it leave out When, Length and For, which the band already says, as the app does. The page's title in the browser tab keeps the full name ("Tennis lesson with Daniel Reyes").
  - The way back shows its words ("Lessons", "Lesson history", "Back to the lesson") beside the arrow; the drawing has the arrow alone.
  - The buttons are the app's action bar, three to a row: Message, Move lesson, Report weather, My coach didn't show up, Disagree ("Report" since 12 Dec 2026), then Cancel lesson last in Danger. They keep hicoach.app's words ("Move lesson", not the drawing's "Move"). Add to calendar is not added: the page did not offer it before.
  - Each fact row has an icon. The place opens Google Maps when HiCoach knows it, as in the app.
  - The notes use the app's labels: "From Daniel", "From you", and "From Lisa" when the other parent booked. They come from one service for the app and hicoach.app (`Student::LessonPage#notes`), in place of "Note from Daniel" and "Your note for Daniel".
  - The coach's request to move is an amber box with Accept and Decline side by side; with several times each Accept is a full row. Payment alerts are amber boxes too. The student's own request and a disagreement are Paper boxes.
  - `Lesson-request.dc.html` draws a lesson the coach asks to move, not a weekly request, so it is followed for that box. The weekly request's page uses the lesson page's layout, with "the Lessons tab" in its sentence in place of "Your lessons".
  - Cancel, move, a skipped week, weather, a no-show and disagreeing open under the same Ink band with the heading in title2, as the app's sheets. Cancelling keeps its one button outlined in Danger, as the brand says for a destructive action; the others have one Emerald button. Each ends with the quiet way back.
  - Free times are grouped by day under the day's name, three to a row, a tick on the picked ones. The first three days show; the rest open in place under "Show 18 more days" (a native `details`, so no new JavaScript), which reads "Show fewer days" while open. The skipped week's suggestions come first, two to a row, as they also say the day.
  - History rows use the app's words: "Tennis with Daniel", then "Chloe", then how it was paid; the place is no longer shown. A cancelled one has a "Cancelled" chip at the right. This replaces piece 1's "The History list keeps its own words for now".
  - A skipped week's sentence on Home drops "No lesson:", which its time block already says: "Daniel is away. Pick another time by Sat 23 Jan." This replaces piece 1's line on it.
- 12 Dec 2026: the student pages' look, piece 3 (the chat with a coach). Each is Recommended: Claude's choice, where the drawings and the spec did not settle it.
  - Report and Block move from under the messages into a menu at the top, behind a round "Report or block" button, as in the drawing and the app. The menu opens as a pop-up with the same forms and words. The spec said "under the messages"; nothing is offered until there is a chat, as before.
  - The way back is the arrow alone, as drawn, with "Messages" for a screen reader. The other pages under a tab keep their words beside the arrow.
  - The box to write in keeps a visible label, "Message Daniel", where the drawing has a placeholder only: a placeholder is gone once typing starts. The send button is the round Emerald arrow, named "Send" for a screen reader.
  - "Chat here is for messages." is dropped. The WhatsApp line stays under the box with a photo icon, as in the app: "Send a photo or video on WhatsApp".
  - Lesson cards follow the app's cards, with their own buttons, rather than the drawing's card that opens as a whole: Confirm while open, "See the lesson" once confirmed (it opens the lesson link's page), "Open booking page" on a booking page card.
  - Days are headings for a screen reader. Each bubble starts with "You:" or "Daniel:" for a screen reader; HiCoach's messages show "HiCoach" on the bubble, as before.
  - The box stays at the foot of the screen above the tabs on screens at least 480px tall. On a shorter screen (a phone on its side, or 200% zoom) it sits under the messages, so it can't cover them, and the page opens on it.
  - What a report came to ("Sent to HiCoach. We'll look at this chat.") and a refused send's reason show just above the box, where the page opens.
  - An empty chat says what to do next in grey in the middle, as in the app ("No messages yet. Ask Daniel a question, or message about a lesson.").
  - An empty chat no longer asks for the live connection. It used to ask, be refused (there is nothing to listen to yet) and ask again for as long as the page was open. It starts listening once the chat has a message.
- 12 Dec 2026: the student pages' look, piece 4 (a coach's booking page and its custom time page). Each is Recommended: Claude's choice, where the drawings and the spec did not settle it.
  - Signed in, the coach is in the Ink band with "Book Daniel Reyes" as the heading, as the app's booking screen has it, and the way back goes to Home. "Message Daniel" is a Paper button in the band. The reply time shows under the price when there is one.
  - Signed out, the coach is in a Paper box with the same heading and Message, then "Anyone can see Daniel's free times. Sign in to ask for one, and you come back to this page." and a "Sign in to book" button that jumps to the sign-in form at the foot of the page. Signing in there comes back to the page, as before.
  - "Where" is not shown beside what the coach teaches: a coach has no area on HiCoach, only a private place their trips start from.
  - The free times are grouped by day as on the move page, reusing its parts: three days shown, the rest under "Show N more days". This replaces the row of seven days to tap (spec updated). A day with no free start is not listed. Morning, Afternoon and Evening stay inside each day.
  - Length and "Who is it for?" use the Lessons tab's switch. "Repeat every week" is a switch row, a tick box drawn as a switch, so it works without JavaScript. The "Picked" box moved from under the starts to just above the money line, so the times, the money and "Ask Daniel" read together.
  - A refused request says why at the top and keeps what was picked: the times, who it is for, the repeat, the class size, the place, who books the court and the note. They are kept in the session for the next page only. Typed words over 1,500 bytes in all are dropped, to keep within the cookie, and the times and choices are kept. A refused custom time goes back to the custom time page with its time, as before.
  - A coach with no free times for the length shows the server's sentence in an empty-state box with "Custom time" in it. Message stays in the band above.
  - The custom time page sits under the same Ink band ("Back to the times", "Custom time", the price line). The answer has an icon beside it, a tick when the coach is free and an exclamation mark when not, so colour is not the only sign. The time and its price sit beside "Next" in one Paper box, as the drawing's foot.
  - On a phone, a control the keyboard moves to is scrolled clear of the fixed tab bar on every signed-in page, not only this one.
- 12 Dec 2026: the student pages' look, piece 5 (the pages the Account tab opens). Each is Recommended: Claude's choice, where the drawings and the spec did not settle it.
  - Each page has the Ink band with the way back to Account and the page's name as a large heading, with the intro under it. The parent link page goes back to Home when signed in and has no way back when signed out. The WhatsApp number page has none, since every page asks for it first.
  - Each child is a row with the name, the age this year and the other parents under it. Tapping it opens the row in place with the change form, Remove (or why the child stays), removing a parent and "Add another parent". The row opens by itself after a refusal about that child and after a link is made. A holiday is a row with its dates (in Sora, as the app's dates) and who is away; tapping it opens the change of dates and "Remove holiday".
  - Removing a child or a parent asks first in a small window, as the app does ("Remove Ethan?", what happens, a Danger button and "Keep it"). The sentences come from the server: "Ethan comes off your list." and, for a parent, "Tom Lee can no longer book for Chloe or see Chloe's lessons." with "Lessons Tom booked stay on Tom's card. Tom is told."
  - A refused form says why under the field it is about, with an icon, a red border and aria-describedby, and keeps what was typed. A refusal about the whole child or holiday shows at the top of its row.
  - With no children or no holidays, an empty-state box says so and what to do ("Add one below, and you can then book lessons for them."; "Away soon? Add the first and last day below, and you see what it changes before anything is set.").
  - The holiday reviews show the server's lines in rows, then one button and "Go back". Removing a holiday uses the Danger button. The warning for a long holiday is in amber.
  - Google Calendar switched off on the site (the test site has no Google keys) shows an empty-state box with "Until then, your lessons and their times are under Lessons." and "See your lessons", so the page is not a dead end. Connected shows a tick beside "Connected to ...".
  - The WhatsApp number page gains a quiet "Sign out" under Continue. Every signed-in page asks for the number first, so on a phone there was otherwise no way to sign out.
- 12 Dec 2026: the student pages' look, piece 6a (a lesson link, its decline question and a package link). Each is Recommended: Claude's choice, where the drawings and the spec did not settle it.
  - The Ink band's heading is the lesson's time while the link waits for an answer, as the drawing and the app have it, and the page's state once answered ("Your lesson is booked", "This time has been taken"). The coach's photo and name sit under it with what the lesson is ("Tennis lesson" or the coach's title). A package link's heading is the package ("10 hours of tennis").
  - The "Waiting for you" chip in the drawing is left out, as the app leaves it out. A booked lesson has the "Booked" chip and a bought package the "Bought" chip.
  - The order is the facts (When, Length, Place, Court, For, Price, each with an icon), Daniel's note, the money lines, then the amber "Accept this lesson?" box with what is paid and how, and Accept and Decline side by side (one under the other when the words do not fit). The drawing puts the amber box first; the facts come first here so the person reads what they accept before the buttons, as the app does.
  - Signed out there is no way back. "Sign in to accept" in the amber box jumps to the sign-in box under it, as on the booking page, and Decline still opens the question.
  - A refused card, or any other refusal after pressing Accept or Pay, shows at the top of the page, where it opens again, as the booking page does.
  - The decline question is a page with the same band as cancelling a lesson: the question as the heading, what is declined and what happens, a Danger outline "Decline" button and "Keep it". The drawing has a sheet with "Go back". The way back to the lesson shows only to someone signed in.
  - Message Daniel is an action tile under the page, as on a lesson's page. After declining, "Message Daniel" is the page's one button instead.
  - The way back goes to Lessons from a lesson link and to Home from a package link, and only for someone signed in.
  - Buying a package happens in one Paper box: "Renew automatically" as a switch row with what it means, the price line, the card line and one Pay button. The bank's approval step is a Paper box of its own. The Airwallex form and its script are unchanged. There is no PayNow, since a package link does not offer it yet.
- 12 Dec 2026: the student pages' look, piece 6b (a group class's page, the payment page and "Your card"). Each is Recommended: Claude's choice, where the drawings and the spec did not settle it.
  - The class page and the payment page have no drawing, so they take the frame of a lesson link. The class page's band has the class's name while it can be joined and the page's state otherwise ("Your place is booked", "This class is full", "Daniel cancelled this class"), with "Booked" or "Cancelled" in a chip. The payment page's band has the page's name ("Approve your payment", "Fix your payment", "Pay for December"). Both have the coach's photo and name with the class or "Tennis lesson" under the heading.
  - Every refusal on the class page shows first, above everything else, whichever form it came from. Before, a refusal showed inside the form it came from.
  - "Me, Lisa" is a switch row, as "Renew automatically" is on a package link. The children's fields sit in a row that opens ("Add a child"), open already when the person has a place (they are adding someone else) or after a refusal. Before, all six pairs of fields were always open.
  - "Cancel your place" is a red tile beside "Message Daniel", as on a lesson's page and in the app's class screen. Its question keeps its words; every choice in it is now a red outline button (before, the first was green and the rest grey).
  - The payment page drops the row naming the lesson or class ("Class: Beginners' clinic with Daniel Reyes"), since the band names it. A deadline is the amber box at the top. "There is nothing to approve" has only the band's way back.
  - "Your card" follows its three drawings but keeps its own words: "Use a different card" (the drawing says "Change card") and the longer card facts, since the spec settles those.
  - Shared change: a fact row's value goes under its name when it doesn't fit beside it, instead of breaking inside a word. At 200% text the place read "Kallan g Tenni s Centr e". This also changes a lesson's page and a lesson link at large text.
  - Shared change: a button the payment and card scripts hide once Airwallex's form is drawn is now really hidden. Before, the page's button style kept it showing, switched off, under the form.
- 12 Dec 2026: the student pages' look, piece 7 (sign-in and the signed-out pages). Each is Recommended: Claude's choice, where the drawing (Welcome) and the spec did not settle it.
  - Signed-out Home is the drawing's Welcome on a page: a tall Ink band with "Your lessons" in the display size at its foot and the sentence under it. The drawing's logo in the band is left out, since the logo bar above already shows it. The other tabs signed out have the usual band with their name and sentence.
  - The sign-in box is a Paper box: the heading, a refusal straight under it, the "New to HiCoach?" line, then Google, Apple and "Sign in with email and password" one under the other at Google's width (320). The email row is drawn as a control with a Grey edge and an arrow, and opens the form under it. "Sign in" is the box's one main button (Ink on Emerald); before, it was the grey second button. On a computer the three ways keep the heading's left edge.
  - A wrong password keeps the email that was typed, and a refused "Email me a code" keeps its email too, so only the password is typed again. This needed one line in each of the two controllers to hand the typed email to the page; how signing in works is unchanged.
  - Forgotten password, the emailed-code page, not found and slow down have their name in the Ink band. Forgotten password and the code page have their way back in the band ("Back", "Use another email"); the code page's Back is still a button that drops the waiting sign-in. A refusal shows first under the band, and the form is a Paper box with its one main button; "Send a new code" is a plain text button under it. Not found ("This link isn't right") gets one button, "Go to your lessons" (Home, which asks to sign in when signed out), so it is no dead end.
  - The reminder-email page keeps its words. The warning is now the amber box, as other warnings on the student pages (it was a red outline), and "Turn reminders back on" is the main button (it was the grey one), since it is the page's only action.
  - The chat signed out has the coach's photo and name in the band, as a signed-in chat does, with the sign-in box under it. The Google Calendar offer is a Paper box with a title.
  - Known limit, from Google: Google's button is never narrower than 200px. At 200% browser zoom on a 390-wide phone it sticks out of the box by a few pixels. The button and its script are unchanged.
- The app's Holidays screens (A9, 3), 12 Dec 2026, Recommended: Claude's choice: the review opens in a sheet over the form, "Change dates" is a screen of its own, removing is the red button, and the Account row no longer opens hicoach.app (the server still sends its address for older builds). The list is in the spec under "The app's Holidays screens".
- 13 Dec 2026: links that open the app, and Android's install referrer (piece 7; spec, line 46, and "How the deep links were built" under it; each is Recommended: Claude's choice).
  - A hicoach.app page the app also shows opens on its screen (the list is in the spec); cancelling opens the lesson; the website's "Sign in" page opens the app's sign-in, or Home.
  - Pages the app doesn't show (paying, the card, a package, a group class, a parent's invitation) and addresses in the wrong shape open in the browser, and the app stays on the screen the person was on; on an iPhone in Safari's view inside the app, so the link doesn't open the app again.
  - Signed out, the app asks for sign-in (and the side, for someone new) and then opens the screen, once. Choosing the coach side drops the link. On the coach side a student page opens the coach's own Home.
  - On Android only the addresses the app shows open it (checked by a test); the lesson link and chat pages stay in the browser, as the app sends people there; booking pages need two to five hyphenated words; Android 11 and older open lessons, requests, skipped weeks and booking pages in the browser; `/sign-in/custom` and `/sign-up/custom`, which Android can't leave out, show in a web view inside the app.
  - Google Play's install referrer is read once after a fresh install, and again at the next start only if the Play Store didn't answer. The coach it names opens after sign-in, once, and only if it answers before sign-in and before any link at that start.
  - The booking page and the lesson link page end with a box, "The HiCoach app", with "App Store" and "Google Play" as secondary buttons and "On an iPhone, tap the link again once the app is installed…". The coach's own page and link don't show it. Only the booking page's Google Play link names the coach.
  - The store buttons point at the live listings (website/build.py's addresses), on the test site too.
- Slice 8's plan, 13 Dec 2026 (`docs/superpowers/plans/2026-12-13-slice-8-notifications.md`; each is marked "Recommended: Claude's choice, 13 Dec 2026" in the spec under "Notifications", "Slice 8's choices"):
  - Every notice HiCoach records goes by push, once, to each phone the person is signed in on, except a switched-off account's cancelled lessons (app only, as the spec says). New chat messages go by push too.
  - Both apps get a list of the last 90 days of notices, from a bell on Home, because the data retention policy already expects one. Tapping a push or a row opens its screen, switching side when needed. hicoach.app gets no list.
  - A phone's push token belongs to one sign-in and goes when that sign-in ends: signing out, switching off, a password change, 30 days.
  - The app asks for notifications once, on the first Home after the first sign-in, with one line saying why.
  - How it asks (piece 2): a sheet over Home with one line and one button, "Continue", that opens the phone's own question (closing it opens the question too, as Apple asks); "once" is the phone's own record, so a new install asks again and a phone that has answered is never asked.
  - Reminders cover what the coach's pop-up lists, and for students lesson links and the coach's requests to move a lesson. Bank approvals keep one notice; disagreements get no reminders.
  - The 4 hours count from the request. A reminder due between 10 pm and 8 am waits until 8 am, except in the last 3 hours before the lesson.
  - One push per person each time reminders are due ("3 requests are waiting for your answer"); none about the same thing within 30 minutes, except weather's every 10 minutes.
  - The coach's reminders and a new request's first notice are alarms; a student's reminders are ordinary notices.
  - The alarm is a full-screen notice on Android and a time-sensitive notice on iPhone, with the notification sound. Not AlarmKit or critical alerts, which ring through silent mode.
  - A new request between 10 pm and 8 am first comes without the alarm, unless the lesson is within 3 hours; the alarm comes with the 8 am reminder.
  - The 30-minute snooze also holds the coach's reminders and the alarm; a new request's first notice still comes, without the alarm.
  - A reminder missed while the server wasn't running is sent when it runs again, if still before the next reminder and the lesson.
  - The lesson reminder goes to everyone who can cancel (the student, or each parent), for lessons and class places; none for a lesson booked after that moment; one due at night goes at 8 pm the evening before.
  - The daily briefing lists tomorrow's confirmed lessons and classes, and isn't sent when there are none.
  - The settings screen shows the phone's permission, the alarm's (coaches) and the briefing switch (coaches); students can't turn off the lesson reminder.
  - An urgent email is skipped when the same notice's push reached a phone that allows notifications; price emails still go to everyone.
  - Chat pushes show the sender and the start of the message, one notice per chat, none while that chat is open.
  - The app's Firebase settings come from Codemagic as build values, not as the two Firebase files.
  - "Add your card to keep your lesson" at the move from v1 is an urgent reminder: push and email at once, then daily at 10 am until the card is added or the lesson is cancelled (built in slice 15).
- 13 Dec: the app keeps Firebase's registration token, though firebase_messaging 17 marks those calls deprecated in favour of Installation IDs; the server's HTTP v1 sender sends to that token. Revisit if Firebase drops the token calls.
- 13 Dec: opening a push (slice 8, piece 4; spec, "Slice 8's choices", "Opening a push"): a tapped notice opens its screen, switching side first; signed out it waits for the sign-in; a notice for another login opens Home only (each push now carries the login's id); Android's channels are "Requests and alarms", "Reminders", "Messages" and "Other", named by the server for each push, the first three shown over the screen in use.
- 13 Dec: chat messages by push (slice 8, piece 5b; spec, "Slice 8's choices", "Chat messages by push"):
  - "None while that chat is open on screen" is judged by the read mark, not the live connection: the push waits 5 seconds and goes only if the reader hasn't read the chat by then. An open chat reads each message as it comes (within a second or two), while an app sent to the background can keep its connection open for minutes, which would have held back pushes the person needed.
  - The body is the message's first 100 characters or so, cut at a word, with "…"; a card's is the line the chat list shows.
  - On the student side the push goes to the person in the chat, the student or the parent who books (one chat with Lisa, not one for each child), as the chat already decides.
  - The push log keeps no words of a chat message, and "Phone notices" in the admin panel says who wrote it and links to the chat instead, so that staff read a chat only on its page, which records each opening.
- 13 Dec: the reminder schedule (slice 8, piece 6; spec, "Slice 8's choices", "The reminder schedule as built"):
  - 10:00 pm itself is quiet: a reminder falling then waits until 8:00 am, and so does a 24-hour reminder that falls at night. A reminder missed while the server slept isn't made up at night (outside the last 3 hours).
  - One push covers what is due to the person in that run, in one form for one thing or several ("A request is waiting for your answer" or "3 requests are…", then the soonest), not the request's first notice again. A coach's opens Requests; a student's opens the soonest lesson or lesson link.
  - The first notice counts for the 30 minutes between reminders, which are counted between the schedule's times, so a reminder made up late can be followed by the next one sooner. Reminders stop when the lesson starts (a weather report's when it ends, a no-show report's at midnight); with several times offered, the soonest one not started counts.
  - A student's reminder goes to whoever claimed the lesson link, else the payer the coach picked, and for the coach's request to move a lesson to the payer, who was told of it.
  - What falls due during a snooze comes when it ends, rather than being dropped.
  - The schedule runs inside the every-minute lapse job, after the lapses, because `config/recurring.yml` has no minute with room for another every-minute job.
- 13 Dec: the student's lesson reminder and the coach's daily briefing (slice 8, piece 7; spec, "Slice 8's choices", the two "As built in slice 8's piece 7" points):
  - "The evening before" is the evening the night starts: a reminder due at 11 pm Thursday or 3 am Friday goes at 8 pm Thursday. "Booked after the moment" is judged at the time it goes; a lesson counts as booked when it was confirmed, moved or came back on, a class place when its student joined, and a lesson brought over from v1 counts as booked in time.
  - A moved lesson is reminded again for its new time if that moment is still ahead when it moves. A reminder missed while the server slept goes later while free cancelling lasts, but waits through the night for 8 am.
  - A class place's words: "Beginners' clinic with Daniel is on Tue 22 Dec, 9:00 am. If you can't make it, cancel your place in the app by Mon 21 Dec, 9:00 am." A parent reads "Chloe's lesson" and "If Chloe can't make it".
  - The briefing counts classes apart ("Tomorrow: 2 lessons and 1 group class, the first at 7:00 am") and leaves out a class its 8 pm check for too few students is about to cancel. It is an alarm in "Reminders" and opens `/briefing?date=…` (the screen comes in piece 9).
  - The briefing switch is a column on the coach's profile now, on for every coach; piece 10 adds the setting that changes it.
- 13 Dec: the alarm when the app is closed (slice 8, piece 8; spec, "Slice 8's choices", "As built in slice 8's piece 8"):
  - The night and the snooze are judged when the request is recorded, by the reminder schedule's own rule; a weather report's first notice rings at any hour, as its reminders do, and a no-show report's never rings at night. A request without the alarm stays in "Requests and alarms".
  - On Android each alarm is a notice of its own (one for each Firebase message, so one handed over twice shows once), full-screen, with the notification sound and no category, so Do Not Disturb and silent mode both quiet it (no category is one of Do Not Disturb's exceptions, as "alarm", "reminder" and "event" are). To be seen on a real phone. If the full-screen notice can't be shown, a plain one shows instead. Firebase keeps an Android alarm an hour for a phone that is off; the next reminder carries the alarm anyway.
  - HiCoach shows over the lock screen only when the alarm opens it, and stops once it leaves the screen; it is not set for the whole app. While the phone is locked, it shows only the alarm pop-up over a cover ("Unlock your phone to use HiCoach." and "Unlock"): Snooze and Close work as they are, and answering, or the cover's button, asks the phone to unlock first and goes on only once it is.
  - The Android 14 question is a sheet on the coach's Home after the notifications question, with "Open settings" and "Not now", once per install.
- 13 Dec: the briefing screen (slice 8, piece 9; spec, "Slice 8's choices", "As built in slice 8's piece 9"):
  - It goes with a swipe up (the way a phone's own alarm and lock screen are swiped away), with a Done button and a screen reader's dismiss for anyone who can't swipe, and then shows Home. A list longer than the screen scrolls; a swipe on its foot still dismisses.
  - It takes the whole screen: no side menu, request pop-up or rain card over it. Those show again on Home.
  - A bad or missing date in its address shows tomorrow. Offline it shows the push's own line with "Try again"; a day emptied since says "Nothing is booked for this day any more."
  - In the browser its address shows Home, as the web app has no briefing.
- 13 Dec: notification settings (slice 8, piece 10; spec, "Slice 8's choices", "As built in slice 8's piece 10"):
  - One "Notifications" screen for both sides, from a row in the coach's settings and one in the student's Account tab. The server keeps only the briefing switch; the screen's words are the app's.
  - The alarm row and the briefing switch are on the coach side only; the student side shows this phone and the line.
  - With notifications off, "Open settings" opens HiCoach's notification settings; a phone that has never asked shows "Turn on notifications", which asks. A coach's alarm: "Open settings" opens the full-screen setting on Android, the notification settings (time-sensitive) on an iPhone. Back from the phone's settings the screen reads the phone again.
  - The briefing switch moves at once and goes back, with the reason under it, if saving fails.
  - The line for what can't be turned off: a coach's "Notifications about anything waiting for your answer can't be turned off."; a student's adds lesson reminders.
  - In the browser: "Notifications come through the HiCoach app on your phone. Open this screen in the app to check them." and no briefing switch, as the web app has no briefing.
- 13 Dec: people with the app leave the urgent emails (slice 8, piece 11; spec, "Slice 8's choices", "As built in slice 8's piece 11"): the email waits 5 minutes for the push's tries and is left out if it reached a phone that still allows notifications; with no such phone it goes at once; a push still not sent after the wait means the email goes too (twice rather than never); "recorded only" counts as not reached.
- 13 Dec: the list of notices (slice 8, piece 12; spec, "Slice 8's choices", "As built in slice 8's piece 12"):
  - One list for the login, with both sides' notices; each row opens on its own side. 30 a page, with "Show more".
  - A row's words are written when the list is read, so they say how things stand now. A notice whose words have gone shows "This has changed" and opens that side's Home, rather than being left out, so the bell never counts a row nobody can see.
  - A notice is marked read when its row is opened; there is no "mark all read". The number shows on a bell on Home, asked for when Home opens, when the app comes back to the front, and when a push other than a chat message arrives with the app open.
  - A cancelled lesson of a switched-off account, never pushed, now has words for the list: "HiCoach cancelled the lesson with Chloe on Sat 19 Dec, 9:00 am. Nothing is charged.", never saying whose account it was.
  - Unread rows have a dot and a heavier title, and a screen reader says "Unread". With none: "No notifications in the last 90 days".
- 13 Dec: the words for every other notice (slice 8, piece 5a; spec, "Slice 8's choices"): each is an ordinary notice in "Other"; the app's own words where it has them, short new ones where it doesn't (a booking accepted or declined, a request that ran out, a lesson link accepted, a class joined, a package bought or renewed, a parent joined, a holiday set); each opens the screen showing the change, else the booking page, the wallet, the family's Lessons, Students away or Home. The person who cancels weekly lessons is still pushed the notice that says so, as it is recorded today.
- 13 Dec: Apple Calendar on the iPhone, the server's part (slice 9, piece 1; spec, "Google Calendar sync", "Slice 9's choices"):
  - Which phones: Apple Calendar is offered in the iPhone app only; Android's calendars are Google accounts, which Google Calendar covers.
  - What it does: what Google Calendar does. An iPhone's busy times block a coach's lesson times and show as "Busy for you" to a student, with the same rules as Google's.
  - One calendar at a time: Google Calendar or Apple Calendar, and Apple Calendar on one iPhone. Turning one on while the other is on asks first ("Google Calendar is connected. Using Apple Calendar disconnects it…", "Apple Calendar is on, on another iPhone.") and then turns the other off.
  - What counts as busy: only each event's start and end leave the iPhone; the server takes nothing else.
  - When they catch up: busy times stay as the iPhone last sent them; they are not read again when a student books.
  - Signing out: the iPhone's connection ends with the sign-in it was turned on in, and its busy times stop counting at once.
- 13 Dec: what the iPhone's HiCoach calendar holds, the server's part (slice 9, piece 2; spec, "Google Calendar sync", "Slice 9's choices"):
  - Where lessons go: a HiCoach calendar the person deletes on the iPhone is made again with every event, and nobody is told, as for Google.
  - Put back, or left alone: as Google Calendar. A coach's event deleted or moved on the iPhone is put back and the coach told in the same words; a student's deleted event stays deleted, and one they changed is left until the lesson changes.
- 13 Dec: the words for an iPhone's calendar (slice 9, piece 3; spec, "Google Calendar sync", "Slice 9's choices"):
  - The words on the screens: the section is "Apple Calendar", with the coach's and the student's sentence, "Changes reach Apple Calendar while HiCoach is open on this iPhone." and "Use Apple Calendar"; Schedule says "Apple Calendar connected"; the Settings row is "Calendar" on an iPhone. The server sends every word.
  - Lines that name calendars say "Google Calendar" only when every calendar they name is Google's, else "calendar" ("The lesson leaves your calendar and Priya's."); the booking page says "your calendar has something then" for an iPhone's busy times.
  - "Add to calendar" is left out for a coach with Apple Calendar on, as for Google Calendar.
  - hicoach.app's Google Calendar page, with Apple Calendar on: titled "Apple Calendar", with the student's sentence as its intro; "Apple Calendar is on, on your iPhone. Your lessons go into it while the HiCoach app is open there."; then what turning off does, in the app's words, with "Turn off" (no question first, as Disconnect).
- 13 Dec: the iPhone's calendars reached from the app (slice 9, piece 4; spec, "Google Calendar sync", "Slice 9's choices"):
  - What counts as busy: events in the chosen calendars that aren't marked free, all-day or declined, never the HiCoach calendar; only their start and end are sent, times that touch are sent as one, and one over 14 days goes in pieces of 14 days or less.
  - An event its organiser cancelled isn't busy either.
  - When they catch up: when the app opens or comes to the front, every 15 minutes while it is open, and when a notification arrives or is tapped; one run at a time, a failed one waits for the next, busy times that fail to send don't stop the lessons syncing, and writing lessons is followed at once by a second sync so HiCoach sees them written. Nothing runs without Full Access.
  - Signing out: the HiCoach calendar leaves the iPhone (if it can't then, the next run with Full Access takes it away). Signing in again finds Apple Calendar off, and turning it on again is one tap with no question from iOS; it isn't turned back on by itself, because the iPhone can't tell signing out with it on from turning it off on hicoach.app meanwhile.
- 13 Dec: Apple Calendar on the coach's calendar screen (slice 9, piece 5; spec, "Google Calendar sync", "Slice 9's choices"):
  - Which calendars: the iPhone's default calendar blocks lesson times to start; the coach ticks others, the ticks stay on the iPhone and only the ticked calendars' busy times are sent, again at once after a tick.
  - The permission: refused or "Add events only" shows the server's line with "Open Settings" in place of "Use Apple Calendar"; Apple Calendar is turned on only with Full Access.
  - Turning it off asks first ("Turn off Apple Calendar?", the red "Turn off", "Keep it"), then says "Apple Calendar turned off.", and the HiCoach calendar leaves the iPhone.
  - On an iPhone the Settings row is "Calendar", also while Google Calendar is off on the server, with the connected calendar as its line; the screen shows Google's part when it can be used, then Apple's. The browser and Android are as before.
  - The sheet before connecting Google Calendar while Apple Calendar is on has "Use Google Calendar" and "Keep Apple Calendar", from the server, and shows wherever the coach connects.
  - Schedule's busy rows say "Busy · Google Calendar" or "Busy · Apple Calendar" from the server's new `busy_label`, so the app never chooses.
- 13 Dec: Apple Calendar on the student's calendar screen (slice 9, piece 6; spec, "Google Calendar sync", "Slice 9's choices"):
  - On an iPhone the screen is titled "Calendar": Google Calendar's part first unless it is switched off on the server, then Apple's, without ticks (the default calendar only). The Account row is "Calendar", also while Google Calendar is off on the server, with the connected calendar as its line.
  - With Apple Calendar on here, its part is headed "Apple Calendar on" and Google's connect button loses its own heading.
  - A Google Calendar that lost its access still gets the "Use Apple Calendar instead?" question.
  - The screen that can't load says "Couldn't load your calendar." everywhere, naming no calendar.
- 13 Dec: the card after a first booking, the server's part (slice 9, piece 7a; spec, "Slice 9's choices", choice 15):
  - The app's booking answer carries `calendar_offer` on a person's first booking while no calendar is connected: Google's words while Google Calendar can be connected, and the iPhone's ("Add your lessons to your calendar") always. The iPhone's button says "Choose a calendar" (Claude's choice; the spec words only the title). hicoach.app's card is as before.
- 13 Dec: the card after a first booking, in the app (slice 9, piece 7b; spec, "Slice 9's choices", choice 15):
  - The card sits at the top of the screen the booking lands on: the lesson's page, the weekly request's page, or Lessons (above "Coming up") when several lessons were asked for. It is a white box like "Your request to move", with the server's title, line and one green button.
  - It shows once: it stays while that screen is open, also when another screen is opened on top and closed again (Lessons, a lesson, Back), and it is gone when that screen is closed or the button is tapped, which opens the app's calendar screen; coming back, it isn't there. Nothing is kept on the phone, so it never comes back, as on hicoach.app.
  - On Lessons it is on "Coming up" only, not on History.
- The holiday's "Send <name> a lesson link" button, 16 Dec 2026 (slice 2; Recommended: Claude's choice): it sits under each lesson in "Stays cancelled" on the done screen, named for the learner's first name (the child's, for a child's lesson), and opens New lesson with that student, sport and length already chosen and the lesson's day and time when still ahead; a lesson with nobody to send to has no button. Worded in `docs/requirements.md`, under "Decisions from the plan review, 7 Dec 2026".
- Accepting a lesson link in the app, 16 Dec 2026 (Recommended: Claude's choice): what Accept needs first (a new name or child, the place) sits in a box above the buttons; accepted, the app stays on the lesson, which now reads as booked, with the server's notice at the foot; a refusal is said at the top, with an "Open hicoach.app" button when hicoach.app fixes it; Decline asks first in a sheet; a decline sent twice tells the coach once. Worded in `docs/requirements.md`, "Accepting in the app".
- Your packages in the app, 16 Dec 2026 (Recommended: Claude's choice): a package whose credit is used up says before its "Turn on" that turning it on buys the next package now, at its price, from the card, and "Turn on" asks first with that sentence. hicoach.app's home doesn't say it yet. Worded in `docs/requirements.md`, "Lesson packages".
- The bottom tab bars at large text, 16 Dec 2026 (Recommended: Claude's choice; waits for Joshua, since `docs/brand.md` says don't clamp text): the tab labels (the coach's five, the student's four) stop growing at 120%, so "Schedule" and "Messages" stay whole at 200% on a 390px phone; the icon, the tap target and a screen reader's word keep scaling. Worded in `docs/requirements.md`, "Large text and the bottom tab bars".
- A court line with no place, 16 Dec 2026 (Recommended: Claude's choice): a "Court or meeting point" typed with no place is refused with "Add the place first, then the court or meeting point." on hicoach.app and in the app, and what was typed is kept, instead of being dropped without a word. Worded in `docs/requirements.md`, "Distance surcharges".
- Wording fixes, 16 Dec 2026 (#436; Recommended: Claude's choice, no money rule changes): a weather report Daniel says no to before the lesson starts says the lesson goes ahead as booked (it is still charged in full once started); a late cancellation Daniel gave credit back for says so ("Daniel gave back 30 min of credit."); and when Tom asks for another time for a skipped week and Lisa's bank wants it approved, he is told it is Lisa's card, with no approve button. Worded in `docs/requirements.md`.

### Not tried for real yet

- Tried later on 22 Dec 2026, in the browser build of the app on the build machine at 390 wide, with sample data and a
  made-up Airwallex. So the items below no longer hold for these three, apart from a phone, the test site and Airwallex:
  - Student app: a package bought with a coach's code. LOOK10 took S$75 off S$750, S$675 was paid, and 1 of the 10 hours
    went to a lesson already booked.
  - Student app: closing an account. A wrong word was refused, "CLOSE" closed it and signed out with "Your HiCoach
    account is closed.", and signing in again was refused.
  - Coach app: the group class form. Sent empty it marked the boxes; filled in it made the class and opened the share
    sheet. A new coach's set-up was gone through as well, apart from the photo and video, which need the storage bucket.
- A student or parent closing their own account (22 Dec 2026). The page on hicoach.app was clicked through on
  the build machine, 390 and 1280 wide, against a local server with sample data and a made-up Airwallex: the
  "Close your account" link under Sign out on Account; the page for a parent with lessons to come ("Finish
  these first", with no field and no button, and a close sent anyway refused); the page for a parent with
  nothing outstanding, a saved card and a child; a wrong word refused under the field; "Keep my account";
  closing, which ends signed out on Home with "Your HiCoach account is closed."; signing in again with the old
  password refused; the keyboard order with a visible outline on each stop; no sideways scroll. One account
  was closed while the made-up Airwallex didn't answer: it closed all the same, the card waited, and the
  hourly run then removed it. The admin panel was clicked through at 1280 and 390 wide with a stand-in for
  staff's Google sign-in: the student's page with "Closed" and no switch button, and the Payouts page's
  "Closed accounts that need you" listing a closed student with credit that arrived later and one whose card
  wasn't removed yet, the link reached by keyboard. Over the local server's API, a coach read the closed
  student's chat with its line and no "Block", was refused when writing ("This person has closed their
  account."), and the coach's reviews page showed "A former student". Not tried: the screen in the student
  app and the coach's chat screen (widget tests only; not run in a browser build or on a phone); the test
  site; text at 200% outside tests; a screen reader; a login that is both a coach and a student, outside
  tests; a real Airwallex removing a card or failing to; a real Google or Apple sign-in to a closed account;
  the admin panel with a real Google sign-in; whether Apple accepts closing as its "delete account". Tests
  cover each of these except Apple's answer. On hicoach.app a person who never gave a WhatsApp number is
  asked for it before Account shows, so before they reach the link; the page itself opens at
  `/account/close` without it.
- A package payment taken once (22 Dec 2026) has run in tests against a stand-in for Airwallex: each order of
  events is forced there (Airwallex's message landing between a press reading a try and giving it up, a lost
  answer, a payment Airwallex won't cancel, money reported for a try already given up), two of them with two
  database connections where one press really waits for the other. hicoach.app's package page was clicked
  through in a browser on the build machine at 390 wide with payments off: the price raised between the page
  being drawn and the press (nothing bought, the sentence, the new price, and a second press buys at the new
  price), the same with a code applied, and the price lowered. Not tried: Airwallex's test system (whether it
  refuses to cancel a taken payment the way the code expects, a lost answer, its message arriving as Pay is
  pressed); two real servers racing; the bank's approval step in a browser, with or without a changed
  price; the app's screen on a phone or in a browser (widget tests only); the test site.
- A coach's promo code on a package (22 Dec 2026; slice 11, piece 15) has run in tests and, for hicoach.app's
  package page, in a browser on the build machine with payments off, at 390 and 1280 wide: a code that works,
  a code for lessons only, one of HiCoach's codes, a code that would leave S$2, a code nobody made, a 100%
  code to "Your package is bought", a 10% code to the end from Daniel's packages page, the same code refused
  a second time, and the keyboard. After the review, at 390 wide: a code applied and its box then emptied
  (bought with the code), a code applied and another typed and never applied (bought with the applied one), a
  code typed and never applied (bought at the full price), and a code stopped between "Apply" and the button
  with "Renew automatically" unticked (nothing bought, the box still unticked). With payments off the button
  says "Get this package" and no card is asked, so nothing there showed "Pay S$915" or took money. Not tried: the test site; Airwallex's test system (a
  card paying the price after the code, a declined card giving the use back, the bank's approval with a
  code, and a 100% code asked of the bank's form); the app's package screen on a phone or in a browser (it
  has only run in widget tests); VoiceOver and TalkBack; a screen reader on the web page. It waits on a
  deploy to the test site and a Codemagic test build.
- Changing the fee (22 Dec 2026) has run in tests, and its admin page was clicked through on Claude's machine
  at computer and phone width. Not tried: the page on the test site; the email reaching an inbox (Claude's
  machine sends no email); the notice on an iPhone and an Android phone; a change that really starts at
  midnight with bookings made on both sides of it; a payment under a new fee in Airwallex's test system; and
  the database update on the test site (it ran on a copy of Claude's sample database, where all 77 lessons
  got the fee HiCoach started with).
- A coach closing their own account (22 Dec 2026) was clicked through in the browser build on the build
  machine, 390 wide, against a local server with sample data: the Settings row, the screen with things
  outstanding, a wrong word refused, closing, the sign-in screen's notice, signing in again refused, the
  load error and "Try again", a lesson that ended two hours ago stopping the coach with the time they can
  close after, on hicoach.app a student reading a closed coach's chat with no box to write in, and in the
  student app the same chat with a menu that has no "Block". The admin panel's Payouts page was clicked
  through at 1280 and 390 wide with a stand-in for staff's Google sign-in and a made-up Airwallex: no notice
  while no closed coach needs anything, then "Closed accounts that need you" with a coach whose student holds
  credit and three whose money can't be paid out, the link to the coach's page by keyboard, and removing the
  coach, after which the line was gone. Not tried: the test site; a phone; text at 200%
  outside tests; the "something became outstanding meanwhile" refusal; the admin panel with a real Google
  sign-in; a real refund to a student's card after removing a closed coach; a real bucket
  refusing a delete; Google's real answer
  when access is given up; a real payout to a closed coach through Airwallex. Tests cover each of these.
- The "Evidence" page for a disputed package (22 Dec 2026, branch `claude/package-dispute-evidence`) has run in
  tests, and on a local server with made-up data in headless Chrome, 1280 and 390 wide: the Disputes page's
  link, the page for a package with lessons and for one with none, a lesson's link, the print button and a
  PDF of the page. Staff sign-in was a local stand-in for Google's check. Nothing has run on the test site, no
  real dispute of a package payment has been answered with it, and nobody has sent its PDF to Airwallex, so
  whether Airwallex and a bank accept the page as it prints is not known. No screen reader has read it.
- A student disputing a package payment with their bank (22 Dec 2026, branch `claude/package-chargebacks`) has
  run in tests, and on a local server with made-up data: the admin Disputes and Unpaid lessons pages and the
  student's "Your card" page, 1280 and 390 wide, in headless Chrome. Nothing has run on the test site or in
  Airwallex's test system, so a real dispute message for a package payment is assumed to look like a lesson's.
  The "Evidence" page for a disputed package is built (the item above). Small gaps, none of
  which moves money: (1) the coach's lesson card, for a booked lesson that still holds credit of a disputed
  package, shows the package's bar as if no credit was taken, and its "to your wallet" line can be a few cents
  low; (2) the student's Packages screen still lists the package with its auto-renew switch and no word about
  the dispute (the notice and "Your card" say it); (3) a coach can stop teaching a sport while a dispute holds
  its credit, and the credit comes back for that sport if the dispute is won; (4) for a "Paid per lesson"
  package, what the student owes is what the wallet received for used credit, so a lesson HiCoach later gave
  back after a disagreement could leave it too high, for staff to correct by hand; (5) when two disputes of one
  purchase swap which has the money, the coach's wallet lists the three entries (off, back, off) though the
  total is right; (6) Airwallex is asked about a dispute a second time while the coach's lock is held, so a slow
  answer holds that coach's other money actions for as long.
- The app's "Update required" screen (22 Dec 2026) has only run in tests. Not tried: the screen on an iPhone
  and an Android phone, its button opening the App Store and Google Play, the check when the app comes back to
  the front, VoiceOver and TalkBack, and the oldest version changed in the admin panel on the test site. It waits on a
  Codemagic test build.
- Slice 8's notifications have never reached a phone. The test site has no Firebase, so its pushes are
  "recorded only". Not tried: a push with the app closed, in the background and open; the alarm over the lock
  screen, on silent and with the sound on; the briefing screen; the Android 14 full-screen question; the bell
  changing when a push arrives; the reminder and briefing times on the clock; VoiceOver and TalkBack. It waits
  on Joshua's steps in "Things only Joshua can do" and a Codemagic test build.
- The import from v1 has only run on a made-up v1 database. The copy of the real one (below) has been
  loaded and counted, not imported, and no real v1 password has been tried in v2.
- The rehearsal copy was made and loaded for real on 12 Dec 2026. On AWS, Claude's helper session made a
  temporary copy of v1's database from a snapshot, wrote the encrypted file and deleted the copy, the
  helper machine, the firewall group and, after the load, the bucket; it found nothing named
  `hicoach-rehearsal` left and v1 as it was (as that session reports; Claude's own check: the download
  addresses answered before the load and lead nowhere after the bucket was deleted). On Google Cloud,
  Joshua ran `bash rehearsal.sh load` in Cloud Shell: 52 tables, 47,157 rows, 5 min 32 s, the fingerprint
  matched, and the script's install of `pg_restore` 17 worked there. The counts are in
  `docs/migration/v1-findings.md`, section 8. Not done yet on the copy: any import, and any question
  beyond row counts. The import's replacing of every email address and phone number is built and has
  only run on made-up people, never on Google Cloud.
- Anything on a real phone: no try of a Codemagic build of v2 is recorded. That includes links that open the
  app and Android's install referrer (13 Dec): the phone handing the app a link, the Play Store's referrer and
  the `play_install_referrer` package have only met fakes in tests, and no Android build was made here.
- On an iPhone, coming back from the card page in Safari's view inside the app may not read the booking
  screen again, so a card just added may not show until the screen is opened again (13 Dec).
- On an iPhone, Google Calendar's way back to the app after connecting is a hicoach.app address, and every
  hicoach.app address now opens the app (13 Dec): connecting a calendar on an iPhone hasn't been tried since.
- Google Calendar has never met a real Google account, on any side (found writing slice 9's plan, 13 Dec): the
  test site has no Google keys, so connecting, a token refresh, busy times from a real calendar and events written
  and put back have only met `GoogleCalendar::Fake` and the sample connections.
- The chat's live connection on hicoach.app has only been seen working on the developer's machine (a coach's
  message on Lisa's open page within a tenth of a second, no reload). On the test site the browser logs an
  error for `/cable` because Claude's own network passes no web socket through: the test site answers
  `/cable` "Page not found", Rails' answer to a request that isn't a web socket, so the request arrived
  without the switch to one. The page then asks every 20 seconds instead. Open a chat on the test site from
  an ordinary browser once and see a coach's message arrive without a reload.
- Forgotten password has sent its email only to a mail server on the developer's machine that delivers
  nowhere. No real email has gone out through Amazon SES.
- Google and Apple for moved accounts has only met made-up people, with Google's and Apple's checks stood
  in. No real Google or Apple token, button or sheet has been through it, on a phone or in a browser. On
  hicoach.app the page for the code was clicked through in Chrome on the developer's machine; the app's
  screen was clicked through as a browser build, never on a phone.
- Switched-off accounts have only met made-up people. The admin panel's "Account" section was clicked
  through in headless Chrome on the developer's machine (switch off, cancel the confirm, switch on again
  by mouse and by keyboard), and so was a switched-off person's sign-in on hicoach.app. The app's sign-in
  screen with the sentence was only run in its tests, not on a phone or as a browser build.
- No holds or charges for a switched-off account has only met made-up people, with a stand-in for Airwallex.
  The "Account" section's counts, its confirm step and its list of lessons taught and not charged were
  clicked through in headless Chrome on the developer's machine, and so was "HiCoach pays Daniel" on that
  list (by mouse and keyboard, at 1280 and 390 px wide, pressed again from a page left open). The 5-minute jobs were only run in tests.
  The line for bookings that couldn't be cancelled, on the page and on the "Account" section, was seen in
  headless Chrome with one made-up broken lesson. The every-minute check was run by hand there and in
  tests, never by the timer.
  Nothing has been tried in Airwallex's test environment: a hold let go, and a kept hold taken after the
  account is switched on again. A hold kept for more than about 7 days may have been dropped by the bank.
  HiCoach then asks Airwallex and tries the saved card afresh. That rests on two things not yet seen in
  Airwallex's test environment: that taking money from a dropped hold is refused, and that Airwallex then
  shows the payment as cancelled. Try both there before launch. Switching off at the same moment as a
  booking was tried with three database connections in the tests, not with real traffic.
- A code sent to one of Apple's private addresses relies on Apple passing HiCoach's email on. Apple only
  does that for a sending address registered with it (Apple Developer, "Sign in with Apple for Email
  Communication"). Check that hicoach.app's sending address is registered before the cutover, and try one.
- The limits on password tries and on forgotten passwords for one connection count by the address Rails takes to be the person's
  (`request.remote_ip`). That has to be the real person's address behind Google's front end on Cloud Run.
  Check it on the test site before launch, and again if a load balancer or a Firebase Hosting rewrite is
  ever put in front.
- Google Calendar's new last step (#733) has only met a stand-in for Google. The server and the app have to be released
  together for it: an older app is told to update. Connect a calendar once on the test site after the release.
- Searches sent in the body (#706) need the server released before the app.
- In Airwallex's test system, saving a card and holding it for a lesson have worked (pull request #186). Still to
  try: the charge at a lesson's end, buying a package, a refund and its fee, a payout, and Airwallex's
  messages to HiCoach.

## Next, in order

1. The student app is built (17 Dec; hand-over `docs/handover/2026-12-17-slice-7-handover.md`). Piece 7, links
   that open the app and Android's install referrer, is not tried on a phone yet (a Codemagic test build, Joshua's).
2. A Codemagic test build on Joshua's phone, so the card (A5) can be tried on a real phone (the card trial).
3. The order decided on 7 Dec 2026 for the slices that are left: 8 (notifications, built 13 Dec 2026), 9
   (Apple Calendar, built 13 Dec 2026; piece 8, the privacy policy's Apple Calendar section, is #395, reviewed by
   Claude in place of the lawyer, Joshua's decision of 16 Dec 2026), then 11 (find a coach) and 15 (the move from v1). Slice 9's plan is
   `docs/superpowers/plans/2026-12-13-slice-9-calendars.md` and its hand-over is
   `docs/handover/2026-12-14-slice-9-handover.md`. What is left of it is Joshua's: the Codemagic iPhone test build
   and a real try, the merge of #395, and App Store Connect's App Privacy answers (see "Things only
   Joshua can do"). The fixes and the two
   group class changes above don't depend on any of these and can be done at any time. Slice 8's hand-over is
   `docs/handover/2026-12-13-slice-8-handover.md`. What is left of it is Joshua's: the Codemagic test build with
   the Firebase values, the Apple and Google Play steps and step 12 in `docs/deploy/staging.md` (see "Things
   only Joshua can do"), then the first try on a phone.

Pieces added on 12 Dec 2026, and where each goes in that order. They are kept apart from the numbered
list so it stays as it is.

- Before the import's credit piece (the plan's piece 5): the "where it came from" value "moved from the
  old app" for credit (the findings, 9.4). A small change to v2. Built 21 Dec: `CreditBatch` source `moved`,
  shown on the admin panel as "Moved from the old app".
- Before the first rehearsal on a real copy: the 2 weeks of grace for cards that did not move, with
  imported lessons inside 24 hours in it (9.11). Built 21 Dec: `Payments::CardGrace`.
- With the rest of the import's piece 2: asking a moved person with no name for one at first sign-in
  (9.14). Built (#469): `users.name_needed`, asked on hicoach.app and in the app before anything else.
- For the rehearsal copy, after Joshua's set-up run: the GitHub button "Run the rehearsal import"; new
  code on the rehearsal site from GitHub, with a way to sign in to it. Replacing every email address and
  phone number is built into the import (12 Dec 2026). Before the first import on the real copy:
  `bash rehearsal.sh site` once, and Joshua's address for the keep list stored as a secret.

Small things to do along the way:

- Written 21 Dec: the set-up script for cloud sessions, `docs/deploy/cloud-session-setup.sh` (Ruby 3.4.13 built
  from source, Flutter 3.50.1 checked against its sha256, the local postgres password, the backend's gems and the
  app's packages). Tried 21 Dec in a cloud session into scratch folders: the first run built and installed
  everything and ended cleanly, a second run skipped every step in 2 seconds. For Joshua: paste the file into the
  "HiCoach Testing" environment's setup script (a session can only edit the environment it runs in), and allow
  `github.com` and `storage.googleapis.com` in its network if a first session reports them blocked.
  Pasted and tried 21 Dec in a fresh session on the environment: the Ruby build stopped because the older Ruby
  that downloads its bundled gems didn't trust the network's certificate. The script now points that Ruby at the
  session's certificate bundle; the fixed script ran cleanly there and is saved in the environment.
  Corrected later on 21 Dec: pointing at the certificate bundle could not help, because the Ruby build downloads
  its bundled gems with `tool/downloader.rb`, which trusts only the certificates shipped in the Ruby source. The
  stored script now fetches those gems with curl before the build, and prints the certificate and proxy settings
  when a step fails. A fresh session on the "HiCoach" environment then ran the stored script from start to end
  in about 4 minutes (Ruby built, Flutter unpacked, the database password set, gems and packages installed), and
  the file in the repo was made to match the stored script byte for byte.

## How the work is run (Decided 7 Dec 2026)

- A slice's open questions are answered in one sitting before its plan is built.
- A plan file holds the plan. Progress notes and rulings go in the handover file.
- A slice is merged in pieces small enough to review in one sitting: the backend first, then the app
  screens.

## Every feature, and the slice that builds it

### Slice 1: foundations (merged)

Accounts and roles; sign-in with email, Google and Apple, including Apple on Android; linking Google
to an existing account; the coach's Home with the month's money; Schedule and the lesson lists;
sample data; the fee calculation with the S$1.04 minimum.

### Slice 2: coach journeys (merged)

Answering requests (accept, decline, competing requests, the answer deadline); accepting a series,
its held time, skipped weeks, lessons created 4 weeks ahead; lesson details; the coach rescheduling
one lesson or changing a series; suggested other times; the coach cancelling; waivers, full or
partial; the coach reporting weather; a coach holiday; penalty points recorded; notifications
recorded but not sent; money and credit decisions recorded but not carried out.

Follow-ups that belong with it: the 7 Dec answers, merged on 7 Dec in pull request #32
(early cancellation is free; a free lesson gives no
credit; a clashing series is accepted with its clashing weeks skipped; a lapsed reschedule tells the
side that asked; withdrawing an unaccepted link; weather for one lesson only, within 2 hours; a typed
reason for "Other"; one notification for "all later"; the long-holiday warning; overlap with a
holiday; who a "told" line names; "credits" on the cancel sheet); and, built since (pull requests #36 and #42), editing or
removing a coach holiday (decided 7 Dec: removing a future holiday restores its series weeks that are
more than 24 hours away); a reschedule request that offers several times (decided 7 Dec).

### Slice 3: lesson links and the student's confirm page

The coach creates a lesson (one-off or a series) and sends it as a link; link addresses and their
random codes; "New student" and claiming a link; the web confirm page with Google or Apple sign-in;
the booking details page; when links close; the coach's public booking page address; Invite students;
editing a lesson's title, notes and place; who books the court. This is the first page a student
sees, and the Airwallex trial uses it.

### Slice 4: payments with Airwallex (being built)

Joshua said on 8 Dec 2026 to build it, with HiCoach as the coaches' business tool and payment
facilitator (spec, "Payments: HiCoach as the coaches' business tool"). The plan is
`docs/superpowers/plans/2026-12-08-slice-4-payments.md`; the trial of the money loop
happens piece by piece on the test site once the Airwallex test keys are stored.

Saving a card with 3-D Secure; Apple Pay and Google Pay; the zero-amount card check at booking; the
hold 6 days ahead; the charge at the lesson's end; failed holds, and a series ending after 3; the
charge at cancellation; the minimum charge and the nothing-to-pay rule; HiCoach's fee (3.6% + S$1
from 11 Dec 2026, and 3.6% + S$0.50 + S$0.50 an hour on a package); distance
surcharges charged to the card; earnings from real charges; the wallet with available and pending
money; withdrawals and Sunday payouts; coaches' payout accounts; chargebacks; "HICOACH" on card
statements. It carries out the money decisions slices 2 and 3 only record.

### Slice 5: packages and credits

Packages of 10 or 20 lessons with a discount and an expiry; credit batches, reservations and
soonest-expiring first; "Paid upfront" and "Paid per lesson"; PayNow, shown first at package
checkout; package links; coach-issued credit refunds; credit given back by waivers, weather and early
cancellations made real; expired credits; a coach who leaves.

### Slice 6: coach set-up

Availability; smart scheduling with travel time; minimum booking notice; sports and rates, and adding
a new sport; distance surcharge tiers; the cancellation window and weather step settings; price
rises; the profile picture and showcase video; the six coach tags; the fee and a suggested price
shown wherever a coach types a price (Decided 11 Dec 2026).

### Slice 7: student and parent core (web first, then the app; built 17 Dec 2026)

Joshua answered its questions on 8 Dec 2026 (spec, "Student side, 8 Dec 2026"): the web pages at
hicoach.app come first, in seven pieces, and the app's student screens follow. The plan is
`docs/superpowers/plans/2026-12-08-slice-7-student-side.md`. The web pages, pieces 1
to 6, are built (11 Dec 2026). Next are the app's student screens, in ten pieces that start with
drawings for Joshua to agree: `docs/superpowers/plans/2026-12-11-student-app.md`. The drawings are
agreed, and signing in to either side, Home, Lessons and a lesson's page are built (11 Dec 2026).
Changing a lesson, booking, the weekly request's page and the screen for a lesson the coach sends are built too (12 Dec 2026), and so is a group class's page, on the server and as a screen in the app. What is left of the app is in "Where things stand". Piece 7, links that open the app, comes after them.

The student's "my coach" home; booking from the booking page, several lessons in one go, for me or a
child; parent accounts and children; the student rescheduling and cancelling, with the early-cancel
wording (decided 7 Dec: cancelling early is free); student holidays, and a coach's holiday for one student; picking another
time for a skipped week; student weather reports and the coach's approval; coach no-show; the
48-hour contest window; links that open the app, and Android's install referrer.

### Slice 8: notifications (built)

Built 13 Dec 2026; the hand-over is `docs/handover/2026-12-13-slice-8-handover.md`. Not tried on a phone yet:
that waits on Joshua's steps in "Things only Joshua can do".

Push, email (Amazon SES) and in-app delivery; the reminder schedule; the alarm-style pop-up; the
coach's daily briefing; the student's lesson reminder; the notification settings screen. First a
check of what iPhone and Android allow (decided 7 Dec; done 9 Dec). The plan for what is left is
`docs/superpowers/plans/2026-12-13-slice-8-notifications.md` (13 Dec 2026).

### Slice 9: calendars

Google Calendar for coaches and students (events created, moved and deleted; busy times block
availability; students see which slots are free for them); Apple Calendar through the phone.
Google's verification of the Calendar permission takes time and should be started early.

Google Calendar is built (9 to 12 Dec 2026), for coaches and students, on hicoach.app and in the app, but has
never met a real Google account. The plan for what is left, Apple Calendar on the iPhone, the card after a first
booking in the app and the privacy policy's Apple part, is `docs/superpowers/plans/2026-12-13-slice-9-calendars.md`
(13 Dec 2026). Its choices are listed there under "Gaps in the spec, and the choices for them".
Apple Calendar on the iPhone is built (pieces 1 to 7b merged, 13 Dec 2026), with the privacy policy's part (8) in #395, reviewed by Claude in place of the lawyer (Joshua, 16 Dec 2026)
(#395); `docs/handover/2026-12-14-slice-9-handover.md` has what was built, what only tests cover and what waits on Joshua.

### Slice 10: chat

Chat carried over from v1, as text and cards with no photos or videos (a button opens WhatsApp for
those); WhatsApp numbers at sign-up; the lesson card and the booking page card; "Seen"; report and
block; messages from HiCoach staff; the coach's response time (spec, Chat, 8 Dec 2026).

### Slice 11: find a coach

hicoach.app/explore and "Find a coach" in the app; matching by location; search by sport and tag;
reviews and ratings; favourite coaches; the verified badge; a coach at 5 penalty points hidden from
search; promotion banners; HiCoach's promo codes and coaches' own.

### Slice 12: coach insights

Month by month: earnings, cancellations, weather stops, hours taught, how full the schedule is;
students who haven't booked in 30 days; students with unused credits; upcoming earnings, student
no-shows, answer speed, profile views; the holiday outlook calendar. Added 8 Dec 2026: the earnings
dashboard (monthly averages, earnings lost by reason, top students, time periods, graphs, and eight
more figures such as real hourly earnings and a yearly income statement), and on the lesson card the
previous notes, the chance of rain and rain check, and the package progress (spec, Coach Home, lesson
cards and earnings data). The weather lines need a weather source (open decision 16) and the chat.
Earnings, Stats, Students away and, on 11 Dec 2026, the last parts (booking page views, returning
students, weather by time of day, the yearly income statement, and travel once a month for each
coach) are built. Left open: whether to add a "Student didn't show up" button, without which no-shows
can't be counted.

### Slice 13: admin panel

Started 8 Dec 2026 at Joshua's request; pieces A (sign-in, staff list, chats; pull requests #93 and #98) and C (coaches,
sports, penalty points; pull request #111) are merged. The plan is
`docs/superpowers/plans/2026-12-08-slice-13-admin-panel.md`.

Staff sign-in with HiCoach Google accounts and 2-step verification; reading chats, with every chat
opened logged; the dispute log and contests; coaches who aren't answering; verifying coaches; promo
codes and banners; settings.

### Slice 14: group classes

A coach creates a class with a capacity, a description and a prerequisite; students join by link or
find it in the app; classes hidden from particular students; what happens when a class isn't full;
paying per class (monthly subscriptions were built, then dropped by Joshua on 11 Dec 2026, and are to be
taken out). Built 8 to 11 Dec 2026: `docs/superpowers/plans/2026-12-08-group-classes.md`.

### Slice 15: the move from v1

The plan for the import is `docs/superpowers/plans/2026-12-12-v1-import.md`; its piece 1 and the first
part of piece 2 (Google and Apple sign-in for moved accounts) are built.

The rehearsal copy of v1 is agreed (Joshua, 12 Dec 2026): `docs/migration/rehearsal-copy-plan.md`. Its
AWS steps (`docs/migration/rehearsal-aws-steps.md`) were run by Claude with the limited login on 12 Dec
2026, and Joshua loaded the copy on Google Cloud the same day (`docs/deploy/rehearsal.md`): 52 tables,
47,157 rows. No import has been run on it.

The import script and its rehearsals on a copy of the live data; the Stripe card export to Airwallex;
cards that don't transfer; coaches setting up payout accounts; account closing and the data retention
jobs; the privacy policy and terms; new passwords and keys; the cutover night and its go or no-go
check (spec, Cutover plan).

### After launch

- AppsFlyer, for iPhone fresh-install links and install attribution (spec: planned for later).

## Things only Joshua can do, and when they are needed

| What | Needed for |
| --- | --- |
| Done 16 Dec 2026: the test site's file storage (`docs/deploy/staging.md`, step 5, and `STAGING_MEDIA_BUCKET`). A photo upload through the API was tried the same day | Photos, videos and files on a disagreement on the test site (issue #252) |
| Airwallex's messages: `docs/deploy/staging.md`, step 9, then `STAGING_AIRWALLEX_WEBHOOK` | Trying refunds, disputes and payouts on the test site |
| The Google Calendar key: `docs/deploy/staging.md`, step 11, then `STAGING_GOOGLE_CALENDAR` | Connecting a calendar on the test site |
| The Codemagic settings and Apple Developer changes in the slice 1 handover's section 8, then a test build on his phone. For slice 8, on that build: allow notifications, then have Daniel get a booking request with the app closed, with the sound on and on silent | The student app's card (A5), and push notifications (slice 8) |
| Done 16 Dec 2026: the test site sends push through Firebase (`docs/deploy/staging.md`, step 12, project `hicoach-app`, and `STAGING_FCM_PROJECT`). Tried the same day: a made-up phone for Lisa was refused by Firebase and dropped, which only happens once Firebase is reached | Seeing the test site's pushes reach Firebase |
| Done 16 Dec 2026: the six Firebase values are in the Codemagic group `hicoach_app_config` (Joshua gave them; Claude added them through Codemagic's API) | Any push on a Codemagic test build |
| Slice 8, an APNs key in Firebase (Project settings, Cloud Messaging, Apple app configuration): nothing to do if the live app has a key there; if it has a certificate, add a key, made in the Apple developer account and uploaded straight to Firebase | Push to iPhones |
| Slice 8, turn on "Push Notifications" (probably on already) and "Time Sensitive Notifications" for the App ID `com.app.hiCoach` in the Apple developer account, so Codemagic's signing profile carries them | Codemagic's first iOS build after piece 2; without them its signing fails |
| Slice 8, Google Play's full-screen notice declaration in Play Console: HiCoach isn't a calling or alarm app, so on Android 14 and later the coach is asked to allow the alarm | An Android build with piece 8 (the alarm) going to Google Play, internal testing included |
| Try one refund in Airwallex's test system, and ask Airwallex whether a refund has a fee | Before launch |
| Confirm with Airwallex what the card check, a payout and a chargeback cost (open decision 2) | Before launch: HiCoach's fee is fixed, so the prices change what HiCoach keeps, not what is built |
| Airwallex's written copy of the answer Neil gave by word on 11 Dec 2026 (open decision 13) | Before any real payment is taken |
| Done 22 Dec 2026: Apple Pay tried on the test site with an iPhone; S$40 was held and not taken. Later, register hicoach.app for it in Airwallex (`docs/deploy/staging.md`, step 13) | Apple Pay on the web pages (slice 4) |
| Turn on Google Pay and PayNow in Airwallex's test account for HICOACH PTE. LTD. (`docs/deploy/staging.md`, steps 14 and 15), then tell Claude, who switches both on for the test site | Trying Google Pay (slice 4) and PayNow for packages (slice 5) |
| Submit HiCoach for Google's approval of the Calendar permission (`docs/deploy/staging.md`, step 11) | Before launch: until then at most 100 Google accounts can connect |
| Slice 9, once the Google Calendar key is on the test site: connect a Google account of his once, in the coach app (Settings, Google Calendar, Connect) and on hicoach.app/account/calendar as a student. Claude can't sign in to Google headless | The first real try of Google Calendar, and before asking Google for its approval |
| Slice 9, on the Codemagic test build on an iPhone: turn on Apple Calendar as Daniel, then book, accept, move and cancel a lesson, delete an event in the HiCoach calendar, add a busy event in the phone's own calendar and see the time crossed out on the booking page; then as Lisa, and sign out (`docs/superpowers/plans/2026-12-13-slice-9-calendars.md`, "Waiting on Joshua") | Trying pieces 4 to 7 of slice 9: only a real iPhone can |
| Slice 9, App Store Connect's App Privacy answers: the app sends HiCoach the times a person is busy in their calendar, linked to their account, for the app's function, not for tracking | The first App Store release with Apple Calendar (slice 9, piece 5) |
| Slice 9, merge #395, the privacy policy's Apple Calendar section (piece 8). Joshua decided on 16 Dec 2026 to skip the lawyer: Claude reviewed it against the code instead | Before launch |
| Ask Airwallex to turn on a name per payment ("dynamic descriptor") on the live account, or check that the account's registered business name already reads as HiCoach. Without it card statements show the registered name, not the "HICOACH" the backend sends (seen on the sandbox, 9 Dec 2026) | Before any real payment is taken |
| Done 12 Dec 2026: the rehearsal copy, Google Cloud. Joshua ran the set-up script in Cloud Shell and it finished; the key check he sent matched. It is billed, about US$15 to US$25 a month while it exists; `bash rehearsal.sh stop` switches the database machine off between rehearsals | The first rehearsal on a copy of v1 (slice 15) |
| The rehearsal copy, AWS, one of two ways (`docs/migration/rehearsal-aws-steps.md`). With the limited login, confirmed on 12 Dec: make the login and put its two values in the Claude environment "HiCoach Testing", part 1, steps 1 and 2 (about 15 minutes). Or by hand: part 2 (about 2 hours) | The first rehearsal on a copy of v1 |
| The rehearsal copy, each time: run `bash rehearsal.sh load`. With the limited login, that is within an hour of Claude handing over the download addresses, and the AWS key is made inactive afterwards (`docs/migration/rehearsal-aws-steps.md`, part 1, steps 8 and 10). By hand, it is part 2, steps 15 and 16 | Every rehearsal |
| After cutover: run `bash rehearsal.sh destroy`, and delete the limited AWS login if one was made | Once cutover is checked |
| Links that open the app on an iPhone: turn on Associated Domains for the App ID `com.app.hiCoach` in the Apple developer account, so Codemagic's signing profile carries it (the app now asks for `applinks:hicoach.app` in `Runner.entitlements`; without it the build's signing can fail) | Codemagic's next iOS build of v2 |
| Links that open the app, when hicoach.app moves to v2: keep `/.well-known/apple-app-site-association` and `/.well-known/assetlinks.json` served as they are now. Both come from the live Firebase setup, not from this repo, and their values (the app ids and signing keys they name) have not been checked against v2's signing (the App Store's team and Google Play's app signing key) | Before the switch: without them links open the browser, not the app |
| A Codemagic test build of v2 on a real iPhone and Android phone, then tap a booking page link and a lesson link, and install from a booking page's Google Play button on Android | Trying piece 7 (links that open the app, the install referrer) |
| The card trial (slice 7 plan, "The card trial"), on the Codemagic test build on a real iPhone and Android phone, as Lisa with Airwallex's test cards: (1) add a card in "Your card": nothing is taken, and a lesson is charged later without Lisa there; (2) a card whose bank asks for approval opens the bank's step and comes back to the app; (3) a card not issued in Singapore is turned away; (4) closing the card screen halfway saves nothing and takes nothing; (5) on "Approve your payment" (a payment session that carries Lisa's customer id), whether Airwallex's form offers "save this card", which the app doesn't want there; (6) what Airwallex's form shows for an amount of 0 when adding a card | Before the app's card screens reach students (piece A5) |
| The OpenWeather key kept in Google's Secret Manager for the test site, `staging-openweather-api-key`, is no longer used since 12 Dec 2026 and can be deleted: `docs/deploy/staging.md`, step 6 | Nothing waits on it; it only tidies up |
