# Slice 5: packages and credits

Plan of 9 Dec 2026. The rules are already in the spec, `docs/requirements.md`: "Charging and
credits", "Lesson packages", "Package money" in "Payouts and earnings", "Coach-issued credit
refunds", "Payment links" (the package link), "Decisions from the plan review, 7 Dec 2026" (Money),
and "Money on the lesson card". This plan says what exists, the order of the pieces, and what
Joshua still has to answer.

## What already exists

- A lesson records how much credit it uses as a number of minutes (`lessons.reserved_credit_minutes`),
  and every screen and sentence already reads it: "1 h of credit reserved from Lisa's package".
  Nothing sets it from a real balance: there is no record of the credit a student has.
- A weather report, a weather cancellation and a waiver record the credit that goes back to the
  student as a number of minutes, in words only. Nothing adds it to a balance.
- Card payments (slice 4) charge "the part credits don't cover" (`Lessons::Payment`), and the
  coach's wallet already has the two kinds of package money: `package_upfront` and
  `package_credit_used`.
- The coach's "Rate and packages" step in settings sets the hourly rate and says "Packages come
  soon" (until piece B). The "Package" choice on New lesson is hidden. The student home has a place for "3 h of
  tennis credit, expires 1 Oct".
- There is no package, no package link, no checkout for one, and no PayNow.

## Pieces (each its own pull request)

- **A, the credit a student has.** A record of every batch of credit: whose it is (the login that
  pays), with which coach and sport, how many minutes, when it was added, when it expires and where
  it came from (a package, weather, a waiver, a coach's refund). Booking reserves from the batch
  expiring soonest; a free cancellation puts the credit back with its old expiry; the lesson's end
  uses what is reserved, then credit added since booking, then the card. A weather cancellation or
  stop, and a waiver, add a new batch. The coach and the student see the balance. No money moves
  in this piece. **Built on 9 Dec 2026** (`credit_batches`, `credit_uses`, `Credits::Settle`): the
  details are in the spec under "The credit a student has". Expired credit simply stops counting,
  so nothing runs every day yet; the daily check comes with piece C, where credit that expires
  unused pays the coach.
- **B, packages a coach offers.** In "Rate and packages": the sport, the hours, the price, how
  long the credit lasts (52 weeks unless changed) and "Paid upfront" or "Paid per lesson"; pause and
  delete. "Paid upfront" is offered only to a verified coach or one who has finished a first package.
  **Built on 9 Dec 2026** (`packages`, `Coach::Packages`, the app's Packages screens): the details
  are in the spec under "The packages a coach offers".
- **C, buying a package.** The "Package" choice on New lesson makes a package link
  (`hicoach.app/p/` and a code). The student signs in, pays by card and gets the credit at once.
  The fee is taken once. "Paid upfront" puts the rest in the coach's wallet at once; "Paid per
  lesson" puts each credit's value in as it is used, with the rounding already decided, and what is
  left when the credit expires. **Built on 9 Dec 2026** (`package_links`, `package_purchases`,
  `Packages::Buy`, `Packages::Earn`, `PackageCreditsJob`, the page at `/p/CODE`, "Package" on New
  lesson and "Send a package" in Packages): the details are in the spec under "Buying a package".
  It has not been tried against Airwallex's test site yet, like the rest of card payments, because
  the test keys are not stored yet.
- **D, PayNow** at the package checkout, shown first, once Airwallex's PayNow can be tried with the
  test keys.
- **E, what the coach sees.** The package progress bar and line on lesson cards ("Money on the
  lesson card"), "A good time to offer Marcus the next package" with its button, and package money
  in Home's figures. **Built on 9 Dec 2026** (`Coach::LessonCredit`, `credit` on the lesson card,
  the app's `HcPackageProgress`): the details are in the spec under "Package progress on the lesson
  card".
- **F, a coach giving credit back** for a lesson, up to 2 weeks after it ("Coach-issued credit
  refunds"). **Built on 9 Dec 2026** (`CreditRefund`, set through `Waivers::Set` like a waiver;
  `refund` in the lesson details; "Give credit back" on the lesson screen): the details are in the
  spec under "A coach giving credit back for a lesson".
- **With the student side:** buying a package from the coach's booking page, and the credit line on
  the student home.

Not in this slice: a coach leaving with unused credits (the refunds decided on 7 Dec 2026), and
subscriptions for group classes.

## Questions for Joshua

The spec leaves these open. Each has a recommendation, which is built unless Joshua says
otherwise.

1. **What sizes can a package be?** The spec says "packages of 10 or 20 lessons" and that the coach
   "sets the hours". Recommended: a package is a number of hours of one sport. The coach picks 5,
   10 or 20 hours or types another number from 2 to 100, and the credit can be spent on lessons of
   any length. Answered by Joshua on 9 Dec 2026: yes, as recommended.
2. **How long does credit last when it doesn't come from a package?** For example the credit a
   student gets when weather cancels a lesson they paid for by card. Recommended: 52 weeks.
3. **Whose lessons can a parent's credit pay for?** Recommended: any of that parent's children,
   and the parent's own lessons, with that coach in that sport. The spec says credit belongs to
   the login that pays.
4. **Can a student choose not to use credit for a lesson?** Recommended: no. Credit is always used
   first, as the spec's rule 2 says, and the card pays the rest.
5. **A package's price.** Recommended: the coach types the price, at least S$1.04. The app shows
   what that is an hour beside the coach's usual rate ("S$90 an hour, S$10 less than your rate"),
   and doesn't require a discount.
6. **Changing a package after someone bought it.** Recommended: a change applies to later
   purchases only. Credit already bought keeps its hours, its expiry and its value to the coach.
   A deleted package can't be bought again; its credit stays.

## What can't be checked until the test keys exist

Buying a package takes the money at once, which is a different Airwallex call from the hold used
for lessons, and PayNow is a QR code the student pays from their bank's app. Both are written from
Airwallex's documentation and tried against the stand-in until the keys are stored.
