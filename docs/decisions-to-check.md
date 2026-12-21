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
  failed payout, money in the wallet with no bank account, and a login that is also a student's or a
  parent's. The other choice for each is to close it for the coach.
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

### A coach's promo code on a package

The full questions, with the S$955 example, are in `docs/roadmap.md` under "Questions for Joshua", and every
choice is in `docs/requirements.md` under "A coach's code on a package". The numbers jump from M35 to M47
because M36 to M46 were taken by other work while this was built.

- **M32. A code that would leave a package under the lowest price a package may have.** Built: the code is
  refused for that package, nothing is bought, and the student reads why: "SUMMER would bring this package
  under S$5.71, the lowest price a 10-hour package can have, so it can't be used here." The other choices are
  to charge the lowest price, or to give the package free.
- **M33. A 100% code on a package.** Built: the package is free, nothing goes through Airwallex, no fee is
  taken and the coach earns nothing for it, when it is bought and when its lessons end, as your 5 Dec rule
  says for any code. A coach can give away 10 hours with one code. The other choice is to refuse a 100% code
  on a package.
- **M34. A package that renews by itself.** Built: the code comes off the first purchase only. A renewal is at
  the package's own price, and the page says so before paying: "SUMMER comes off this purchase only, so a
  renewal costs the full price, S$955 today."
- **M35. When a use counts.** Built: when the student presses the button, not when the card has paid. A
  declined card gives the use back at once. A bank form that is never finished can hold the use for up to 2
  days, so someone who never pays can hold the last use of a limited code that long. Nothing is built for
  PayNow, because a package can't be paid by PayNow in v2 yet: its use must be decided when PayNow is built.
- **M47. Money given back follows what was charged, not the full price.** Built: a coach who is removed pays
  back unused credit at what the student paid for it, and a bank that takes a package payment back takes from
  the coach only what was charged. For S$955 with S$40 off, the card paid S$915 and the coach received
  S$876.56, so S$876.56 is what a full chargeback takes from the wallet. A free package pays nothing back.
- **M48. A free package still needs a saved card on the one-click button.** Built: with payments on, a student
  with no card is asked for one before the button works, even when the code takes the whole price, as for
  every package before. A card is also what a renewal would charge. The other choice is to ask for no card
  when nothing is paid.
- **M49. "Renew automatically" starts ticked on a free or discounted package too.** Built: the box starts
  ticked as on any package (M21), and the renewal later charges the full price. The page says so before
  paying. The more careful choice is to start it unticked whenever a code is applied.
- **M50. A code may bring a package to exactly the lowest price.** Built: it is allowed. The fee then takes
  all of it and the coach earns S$0. For 10 hours that price is S$5.71 and the fee is S$5.71. The other
  choice is to refuse a code unless the coach earns something.
- **M51. A code that stops while the bank is approving the payment.** Built: when the bank wants to approve a
  payment, the student keeps their use of the code from the press of the button. When they open the bank's
  form through the same link, it asks for the price they pressed, even if the coach stopped the code or it
  reached its limit in between. The use is given back if they go on without the code, and after 2 days if
  they never come back. Until then that student can't use the code anywhere else. The other choice is to
  charge the full price once the code has stopped, with a sentence that says why.
- **M52. The web button pays for the code that was applied.** Built: the button takes the amount it shows. A
  code typed in the box and never applied takes nothing off, and emptying or changing the box after "Apply"
  doesn't change what is paid. The other choice is to apply a typed code first and show the new price before
  anything is paid.

## Money decisions in work that is not merged yet

Nothing is waiting here now.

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
- **P2. A student or parent closing their account.** Not built. Eleven questions are in `docs/roadmap.md`:
  unused credit, booked lessons, money owed, the saved card, children, chats, reviews. Apple asks for a way to
  delete an account inside the app, so this is needed before the student app goes to the App Store.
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
- **S7. A coach's promo code on a package, the screens** (26 choices; "A coach's code on a package"). On
  hicoach.app the buy box has a "Promo code" row only while the coach has a code for packages running, with
  an "Apply" button that shows the new price before anything is paid. The app's package screen has the same
  row and asks the server as the student types. Eight matters of taste:
  1. On the web a refused code is taken out of its box. In the app it stays in the box.
  2. The row sits flush in the buy box, with no line above or below it.
  3. The code's sentence and the payment sentence run on as one paragraph above the button.
  4. An open row shows "Promo code" twice, as the row's name and as the box's label. The booking page does
     the same.
  5. With a code applied, the "Renew automatically" hint is four sentences long.
  6. A refusal is a red box on the web and small red text under the field in the app.
  7. "Apply" is the site's pale-edged second button, whose edge is faint against the box.
  8. The address keeps the code as it was typed ("promo_code=summer") while the page shows it in capitals.

## Design findings waiting for your pick

- The student pages' other 17 findings.
- The coach screens' 25 findings, less the 3 already fixed (`docs/reviews/2026-12-16-coach-screens-design-audit.md`).
- The student app's findings 3 to 6 (`docs/reviews/2026-12-20-student-app-design-audit.md`).
- Whether hicoach.app's home page swaps its mockup screens for photos of the built app.

## Not tried for real

Everything above has run in tests, and most screens were clicked through in a browser on this machine. None of
it has run on the test site, in Airwallex's test system, or on a real phone, and no screen reader has read it.
The list is in `docs/roadmap.md` under "Not tried for real yet".

- **A coach's promo code on a package.** The web page was clicked through with payments off only, so no card
  was asked and no money moved. Not tried: payments on (a card paying the price after the code, a declined
  card, the bank's approval with a code, a 100% code), the app's package screen on a phone, a screen reader,
  and the test site.
