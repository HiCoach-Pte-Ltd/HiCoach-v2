# Decisions to check

Joshua asked on 22 Dec 2026 for the build to keep going without waiting on him, and for every decision made
along the way to be put in one list he can read at his own time. This is that list. It starts on 21 Dec 2026,
when the build loop began building everything that was not built yet.

How to use it:

- Nothing here stops the build. Each item is already built in the way the "Built" line says.
- To change one, reply with its number and what you want, for example "M4: give it back".
- The money items come first. Please read those before launch. The screen items need no reply unless you want
  a change.
- The full wording of each item, with its examples, is in `docs/roadmap.md` under "Questions for Joshua" and
  "Decisions made for Joshua", and in `docs/requirements.md` under the heading named in the item.

One thing to know about how this list was made. Before 22 Dec the build loop stopped at any open question about
money and built nothing until Joshua answered. From 22 Dec it builds the cautious choice, marks it here as a
money decision, and moves on. Nothing goes live from this: the live deploy, the Airwallex keys and the cutover
stay with Joshua. Legal text, privacy text and anything that needs Joshua's accounts are still never decided
for him.

## Money decisions, built and merged

Each is built as the "Built" line says and can be changed.

### Promo codes on lessons

- **M1. "New students only" on a HiCoach code.** Does "new" mean new to HiCoach or new to that coach? Built: a
  HiCoach code has no "new students only" box until you answer. Recommended: new to HiCoach.
- **M2. Who makes HiCoach codes.** Built: only the staff who approve payouts. The other choice is all staff.
- **M3. "A set number of weeks" on a weekly lesson.** Built: weeks on the calendar from the first lesson, so a
  week the coach is away is lost. The other choice is to count lessons taken.
- **M4. Credit that arrives after booking and pays for the whole lesson.** Built: the code takes nothing off
  and the student's one use is still spent. Recommended: give the use back.
- **M5. One request for several lessons.** Built: the code comes off one lesson, the earliest a card pays for.
  The other choice is every lesson in the request.
- **M6. A lesson put back on after a free cancellation.** Built: its use counts again, so a "10 uses" code can
  reach 11. The other choice is to take the code off that lesson.
- **M7. HiCoach's part after a disagreement gives a lesson back.** Built: the coach gives back only what the
  student was charged and keeps what HiCoach paid. Recommended: take HiCoach's part back in the same share.
- **M8. No limit on what HiCoach pays for one use.** Built: none. A coach at S$1,000 an hour and a 100% HiCoach
  code on a 2-hour lesson costs HiCoach S$1,927. Recommended: a most-HiCoach-pays amount on each code. Until
  you answer, make HiCoach codes an amount off, or a percentage with a small number of uses.
- **M9. A weather cancellation with a HiCoach code.** Built: the coach gets HiCoach's part and the student gets
  the hour back as credit. The other choice is that HiCoach pays nothing for a weather cancellation.
- **M10. HiCoach's part when the student's card is still unpaid.** Built: the coach gets HiCoach's part when the
  lesson ends. The other choice is to wait until the student has paid.
- **M11. A stopped HiCoach code on a weekly lesson already booked.** Built: the weekly lesson keeps its discount
  for as long as the code said, and HiCoach keeps paying. The other choice is that stopping ends it.
- **M12. A HiCoach code limited to lesson days, on a weekly lesson.** Built: each week is checked on its own
  day, so weeks after the last lesson day are full price.
- **M13. The same word as a coach's code and a HiCoach code.** Built: on that coach's page the coach's own code
  wins while it runs, so the coach pays for the discount.
- **M14. Rounding a percentage.** Built: the part of a cent is dropped. 33% off S$85.50 takes S$28.21 off.
- **M15. An amount off.** Built: a coach can type from S$1 to S$1,000.
- **M16. The coach's yearly income statement.** Built: HiCoach's part is counted under "Students paid" and "You
  received". Recommended: its own column, "HiCoach paid".
- **M17. "Paid to coaches" in the admin panel.** Built: the sum HiCoach paid coaches for each code, which is a
  little less than what students saved, because the fee is smaller on a smaller card payment.

### Buying a package from a coach's booking page

- **M18. Package prices are public.** Built: anyone can read a coach's package prices on hicoach.app without
  signing in, as they can read the hourly rate. The page is kept out of search engines.
- **M19. Every active package is listed.** Built: the coach can't hide one package from the page.
- **M20. No packages while the page takes no bookings.** Built: a coach whose page is closed to bookings sells
  no packages from it either. Links the coach sends still work.
- **M21. "Renew by itself" starts ticked**, as on a link the coach sends. The student can untick it before
  paying.

### When a bank takes back a package payment

The full questions, with the S$955 example, are in `docs/roadmap.md` under "Questions for Joshua".

- **M22. What a used hour is owed at.** Built: the coach's share of the hour (S$91.51 in the example), not the
  price the student paid (S$95.50). HiCoach loses its fee.
- **M23. Credit a booked lesson holds.** Built: it stays with the lesson, and the student owes for it once the
  lesson is taught. The other choice is to cancel those lessons free.
- **M24. Unused credit that had already expired.** Built: it is the coach's and the student isn't asked for it.
- **M25. A dispute of part of the payment.** Built: nothing moves by itself, and staff settle it by hand.
- **M26. What the student owes.** Built: no card is tried. The student can't book until staff mark it paid.
- **M27. A dispute won after the student already paid what was owed.** Built: staff settle it by hand.
- **M28. When the credit is taken.** Built: as soon as the bank opens the chargeback, before it rules, as for a
  lesson. Your words were "if the bank rules against us".
- **M29. A package already part-refunded to the card before the dispute** (the coach was removed). Built: that
  refund isn't added to what the student owes. Staff are told on the dispute's page to settle it by hand.
- **M30. The student's other packages still renew by themselves while they owe money**, though buying by hand
  is refused. Built: left as it is.
- **M31. Airwallex's dispute fee.** Nothing says who bears it and nothing is built for it, so HiCoach bears it.

### A coach closing their own account

The full questions are in `docs/roadmap.md` under "Questions for Joshua", numbered 1 to 17.

- **M36. The wallet at closing.** Built: closing asks for a withdrawal of everything available, staff approve
  it with Sunday's list as usual, and money that arrives later is asked for every hour. The coach asks for
  none of these withdrawals themselves: the Close your account screen says the wallet "is paid to your DBS /
  POSB account ending 4321 on Sun 13 Dec, as usual", and nothing in the terms says it yet.
- **M37. What stops a coach closing.** Built: credit students still hold, lessons, weekly lessons and classes
  to come, money owed, requests waiting, links the coach sent that nobody has answered, a lesson still being
  charged or decided, a disagreement not decided, earnings inside their 48 hours, any lesson or class that
  ended less than 48 hours ago (a student can still disagree with it, even when it earned nothing), a held or
  failed payout, and money in the wallet with no bank account. A login that is also a student's or a
  parent's closes once, with both sides clear (M68). The other choice for each is to close it for the coach.
- **M38. Credit that was not bought** (weather, given by the coach or by HiCoach) stops closing too, and
  nothing pays it back. Staff settle it by hand.
- **M39. An open card dispute or a student's unpaid late charge** doesn't stop closing.
- **M40. A closed account can't be opened again**, and the same email can't sign up again.
- **M43. A closed coach's money that can't be paid out**: a payout the bank turns away after the coach
  closed, or money that reaches a closed coach who has no bank account (an empty wallet needs none to
  close). Built: nothing moves. The Payouts page lists the coach at its top with the amount and the reason,
  and the coach can't sign in to add or correct a bank account. Who contacts the coach, and how it is paid,
  is not decided.
- **M44. A closed coach's wallet that goes below zero later** (a chargeback, or a disagreement decided for
  the student). Built: nothing collects it, so HiCoach carries the amount. The other choice is to hold
  something back when a coach closes.
- **M45. Credit that reaches a student after the coach closed** (a package paid for as the coach closed,
  credit given back after a disagreement, or a package dispute won after closing). Built: the student keeps
  the credit they paid for, the coach's wallet is not paid out while package credit is unused, and staff see
  the coach at the top of the admin panel's Payouts page, under "Closed accounts that need you", with what
  would go back. Staff pay the student back by removing the coach from the coach's page. The other choice is
  to pay it back without staff.
- **M46. That credit, if nobody removes the coach.** Built: nothing new. The credit reaches its last day a
  year later like any other, what expires is the coach's, and the next hourly run asks for it to be paid to
  the closed coach. On a S$955 "Paid per lesson" package that is S$915.12 to the coach and nothing back to
  the student. Recommended: staff remove the coach within the week, prompted by the Payouts page. The other
  choice is to refund such credit to the card by itself when the coach closes.

### A student or parent closing their account

Built 22 Dec 2026 without your answers to the eleven questions, each on the side that moves no money. The
questions, with what is built for each, are in `docs/roadmap.md` under "Questions for Joshua"; the full rules
are in `docs/requirements.md`, "A student or parent who leaves".

- **M60. Unused credit stops a student or parent closing.** Built: credit of every kind counts, bought or
  given back with no price. The screen says how much with which coach and "For money back instead, write to
  HiCoach." Closing pays nothing back and takes nothing away. The other choices: pay it back as removing a
  coach does, or let them give it up by typing a word.
- **M61. Lessons, weekly lessons and class places stop closing.** Built: closing cancels nothing, so they
  cancel each one themselves under the usual rules and a late cancellation is charged as usual. A lesson or
  class still being charged stops it too. The other choices: closing cancels them under the usual rules, or
  cancels them free.
- **M62. The 48 hours after a lesson or class stop closing.** Built: the person reads "You can close your
  account after Mon 14 Dec, 8:00 am." A person who has closed can't sign in to report a problem with the
  lesson. The other choice is to let them close and lose the 48 hours.
- **M63. Money owed and open matters stop closing.** Built: an unpaid lesson or class place, credit used
  from a package the bank took back, a weather or no-show report the coach hasn't answered, and a
  disagreement HiCoach hasn't decided. A card that couldn't be held leaves nothing owed, since the lesson is
  cancelled at once.
- **M64. An open card dispute stops the person who pays from closing.** Built: until the bank has decided.
  If the bank takes the money they can come to owe for hours they used, and if it doesn't, their credit comes
  back; both need an open account. A coach can close with a student's dispute open (M39). The other choice
  is to let the student close too.
- **M65. What closing cancels, free.** Built: requests still waiting, lesson links, new times and package
  links sent to them, and waiting-list places. Nobody is charged, and packages stop renewing by themselves.
- **M66. The saved card.** Built: closing takes away HiCoach's permission to charge it at Airwallex. If
  Airwallex can't be reached the account still closes, HiCoach tries again every hour, never charges the card
  meanwhile, and the Payouts page lists the person until it is done. Payment records stay.
- **M67. Credit that reaches a closed student later** (for example a package whose payment the bank took as
  they closed). Built: nothing pays it back by itself. HiCoach is told every hour and the Payouts page lists
  the person under "Closed accounts that need you", for staff to settle by hand. If nobody does, it runs to
  its last day like any other credit. The other choice is to refund it to the card.
- **M68. A login that is both a coach and a student or parent.** Built: one close of the login, from either
  app's screen, and both sides must be clear. The other choice is two closings, one for each side.

## Money decisions in work that is not merged yet

The promo code on a package is being built now, to the rules below. It moves to the section above when it
merges, and this list is corrected then if the build ended differently.

### A coach's promo code on a package

- **M32. A code that would leave a package under the lowest price a package may have.** Built: the code is
  refused for that package and the student reads why.
- **M33. A 100% code on a package.** Built: the package is free, nothing goes through Airwallex, no fee is
  taken and the coach earns nothing for it, as your 5 Dec rule says for any code.
- **M34. A package that renews by itself.** Built: the code comes off the first purchase only. A renewal is at
  the package's own price, and the page says so before paying.
- **M35. When a use counts.** Built: when the package is bought. It is given back if the payment fails.

## Money questions with nothing built

- **M41. Changing the fee in the admin panel.** Five questions, each with a recommendation, in
  `docs/roadmap.md` under "Questions for Joshua": which of the four numbers can change, weekly lessons booked
  before the change, packages that renew after it, the lowest card payment, and how coaches are told. It is
  built next, with the recommendations, unless you say otherwise.
- **M42. Money Airwallex's card screen took that HiCoach only meant to hold.** Recommended: send it back at
  once and hold the card again.

## Privacy and legal: yours alone, nothing decided for you

- **P1. What closing an account deletes.** The retention policy's "at once" list names photos, the video, the
  password and the calendar connections. The WhatsApp number, bio, bank record and the Google or Apple ids are
  kept. Whether they should go needs the policy changed.
- **P2. A student or parent closing their account.** Built 22 Dec 2026, in the student app (which is what
  Apple asks for), on hicoach.app and on the server. The money side is M60 to M68. Nothing about privacy was
  decided for you: only the retention policy's "at once" list is deleted (the password, sign-ins with their
  phones, calendar connections), and no child's profile is deleted or changed. Left for you, in
  `docs/roadmap.md` under "Questions for Joshua": a child's profile when the last parent closes, which the
  policy has no row for; the saved card's own record and the customer record at Airwallex, which are kept;
  whether a closed student leaves their coaches' Students lists, as the policy's "other people's lists" may
  mean; and the name, email, WhatsApp number and Google or Apple id, kept as for a coach (P1).
- **P3. The retention policy** needs three rows changed after your 21 Dec answers.
- **P4. Crash reports and Firebase Analytics** need your accounts and a line in the privacy policy.
- **P5. The terms and the privacy policy.**

## Choices on screens: no reply needed unless you want a change

Each is marked "Recommended: Claude's choice" in `docs/requirements.md`.

- **S1. The promo code field in the student app's booking screen** (8 choices; "The code field in the student
  app's booking screen").
- **S2. The admin panel's "App versions" page** (6 choices; "Update required"). Any staff member sets the
  oldest version of the app that may be used. A version newer than every phone signed in is refused, so nobody
  can lock every phone out by a typing mistake. Your steps are in `docs/deploy/joshua-steps.md`, section K.
- **S3. Buying a package from a coach's page** (19 choices; `docs/roadmap.md`, "Decisions made for Joshua").
- **S4. A coach's promo codes in the coach app** (11 choices; "A coach's own codes in the app").
- **S5. A coach closing their account, the screen** (15 choices; "A coach who leaves"). Three matters of taste:
  the sign-in screen shows "Your HiCoach account is closed." in the red notice style, the Settings row sits
  above Sign out, and the "finish these first" rows can't be tapped. A student's chat with a closed coach has
  no "Block" in its menu, only "Report this chat". The admin panel's Payouts page shows "Closed accounts that
  need you" at its top, only while a closed coach has something staff must settle.
- **S6. The "Evidence" page for a disputed package** (6 choices; "Chargebacks in the app"). It works as a
  lesson's does: staff print it or save it as a PDF and send it in Airwallex's web app, and HiCoach's server
  sends nothing to Airwallex. It lists the purchase, what became of the credit, the lessons paid with it and
  the chat. It leaves off what the dispute took from the coach's wallet and what the student owes, which stay
  on the Disputes page.
- **S7. A student or parent closing their account, the screens** (17 choices; "A student or parent who
  leaves"). The app's screen is the coach's screen with the student's sentences, opened from the last row of
  Account. On hicoach.app, "Close your account" is a quiet link under "Sign out" on the Account page, and its
  page has an outlined red "Close my account" button and a "Keep my account" link. After closing, hicoach.app's
  Home page says "Your HiCoach account is closed." above the sign-in box, in the quiet notice style (the coach
  app's sign-in screen says it in red). A coach's chat with a closed
  student has no "Block" and no WhatsApp link. A closed student's review reads "A former student". The admin
  panel's student page shows "Closed", and the Payouts page's "Closed accounts that need you" also lists
  closed students who hold credit or whose card isn't removed yet.

## Design findings waiting for your pick

- The student pages' other 17 findings.
- The coach screens' 25 findings, less the 3 already fixed (`docs/reviews/2026-12-16-coach-screens-design-audit.md`).
- The student app's findings 3 to 6 (`docs/reviews/2026-12-20-student-app-design-audit.md`).
- Whether hicoach.app's home page swaps its mockup screens for photos of the built app.

## Not tried for real

Everything above has run in tests, and most screens were clicked through in a browser on this machine. None of
it has run on the test site, in Airwallex's test system, or on a real phone, and no screen reader has read it.
The list is in `docs/roadmap.md` under "Not tried for real yet".

- A student or parent closing their account (22 Dec 2026): the page on hicoach.app and the admin panel were
  clicked through on this machine at 390 and 1280 wide. The screen in the student app has run in widget tests
  only, and whether Apple accepts closing as its "delete account" is not tried.
