# Five emails to Airwallex, ready to send

Drafts for Joshua (23 Dec 2026). Copy one, fill in what stands in `[SQUARE BRACKETS]`, and send it. Nothing in HiCoach sends them.
The email about moving the saved cards is a sixth one, in `joshua-steps.md`, Q.

## Before you send

1. **Find two things.**
   - `[NAME]`: your contact at Airwallex.
   - `[ACCOUNT ID]`: open <https://www.airwallex.com/app> and sign in. Go to **Settings → Account details**. It is under **Account
     Information**. Take the account ID and not the organisation ID. It isn't a key: it only says which account you mean.
2. **Send each one as a new email,** from your HiCoach address to the address your contact at Airwallex writes to you from. All five
   can go on the same day. They are separate so that each gets its own answer.
3. **Never add** an API key, a webhook's secret, a password, a card number, or a coach's or student's name.
4. **No answer after a few working days?** Sign in at <https://www.airwallex.com/app> and paste the same words into the chat there.
   If you can't sign in, use <https://help.airwallex.com/hc/en-gb/requests/new>.
5. **When an answer comes,** paste it to Claude without the account ID. Keep Airwallex's email: number 2 is the one you may have to
   show later.

If Airwallex's page doesn't tell you whether the real account is approved (`joshua-steps.md`, Q, step 1), add this line to the first
email you send: "Is our account approved for taking payments and for sending payouts?"

| | Asks for | What the answer unlocks | How urgent |
|---|---|---|---|
| 1 | The price of nine things, and two questions about refunds | Knowing what HiCoach keeps of each payment, whether it sees a refund you make by hand, and whether a refund can still fail once it is accepted. HiCoach's own fee doesn't change by it | Before the first real payment |
| 2 | A written yes to how HiCoach takes and pays out money | The first real payment and the first real payout. Both wait for it | **Send this one first** |
| 3 | HICOACH on card statements | Students recognise the payment, so fewer of them ask their bank about it. Nothing is left to build | Before the first real payment |
| 4 | Whether the account is ready for Apple Pay, Google Pay and PayNow on hicoach.app | Switching the three on once the live server is up (`live.md`, step 6, item 6). Cards work without them | The least: any time before then |
| 5 | What the card form in the Android app sends | The last ticks on Google's Data safety form. Airwallex has a page about this for the iPhone, and none was found for Android | Before the app is sent to Google Play |

## 1. What things cost

> **Subject:** What each of these costs on our account
>
> Hi `[NAME]`,
>
> HiCoach is a Singapore app where students book and pay sports coaches. Our account ID is `[ACCOUNT ID]`.
>
> I'd like to know our costs before we take the first real payment. Your Singapore fee schedule of 1 December 2026 lists S$0.50 for
> each attempted or actual transaction, S$0.50 for each refund request, S$15 for each chargeback request and S$0 for a local payout.
> Could you write the price on our account after each line?
>
> 1. A payment with a card issued in Singapore. I have 3.3% + S$0.50.
> 2. A PayNow payment. I have 1% + S$0.50.
> 3. A customer saves a card and nothing is charged (a check for S$0).
> 4. A card is held for 6 days, then the hold is released and nothing is charged.
> 5. A card is held and then charged. Is S$0.50 taken once or twice?
> 6. A card is declined.
> 7. A refund. Do we also get back the fee on the first payment?
> 8. A chargeback. Do we get the S$15 back if we win?
> 9. A payout in Singapore dollars to a bank account in Singapore.
>
> Is GST added to any of these?
>
> When somebody refunds a payment in Airwallex's web app, is that refund in the list of the payment's refunds that the API returns?
>
> Can a refund still fail after its status is ACCEPTED, and do you send a webhook then?
>
> Thank you,
> `[YOUR NAME]`
> HiCoach

## 2. Our setup, in writing

Read this one twice before you send it. It says how HiCoach handles other people's money, so every line has to be true. It was written
from `docs/requirements.md` ("Payouts and earnings"). If a line isn't how you described it to Airwallex, tell Claude first.

> **Subject:** Please confirm our payment setup in writing
>
> Hi `[NAME]`,
>
> HiCoach is a Singapore app where students book and pay sports coaches. Our account ID is `[ACCOUNT ID]`.
>
> On 11 December you told me that our setup is okay. I'd like to have that in writing before we take the first real payment. Could you
> reply that all five points below are fine for our account, or tell me which one isn't?
>
> 1. The coaches are independent. Each runs their own business and sets their own prices. HiCoach takes the students' card and PayNow
>    payments for those lessons on its own Airwallex account.
> 2. HiCoach keeps its fee and records what it owes each coach. A coach can ask for the money from 48 hours after a lesson, and we pay
>    it out on Sundays. Until then it stays in HiCoach's Airwallex account.
> 3. Some students buy a package of lessons in advance. Depending on the package, the coach is owed the money when it is bought, or
>    lesson by lesson.
> 4. We send the payouts through your payout API, in Singapore dollars, to a bank account in Singapore that the coach gives us.
> 5. The coaches have no Airwallex account of their own. On 7 December you told me that connected accounts are no longer offered for
>    this. For each coach we give you the bank, the account number and the name on the account.
>
> If you need anything else from the coaches or from us, please tell me what it is.
>
> Thank you,
> `[YOUR NAME]`
> HiCoach

### Two more things to ask in email 2 (Claude's suggestion, 25 Dec 2026)

Airwallex's own rules for Singapore name both, so a yes to the five points may not cover them. If you agree, paste these two above "If you need anything
else". If the email has gone already, send them as a reply to it.

> 6. Your Acceptable Use Policy says that marketplaces, and collecting funds for others, need your approval. Clause 8.4(a) of your Payments
>    Terms speaks of services that we sell and supply as principal, and here the coaches supply the lessons. Is our account approved for this?
> 7. A package of lessons can renew by itself: when its last hour is booked, the student's saved card is charged for the same package again,
>    at the package's price that day. If that price has gone up since the last purchase, we ask the student first. A promo code comes off the
>    first purchase only, and the page says so before they pay. The box "Renew automatically" is normally ticked when the page opens. The
>    student can untick it, and turn it off at any time. Clause 10.1 asks for your written agreement to recurring payments. Do you agree to
>    this, and may the box be ticked from the start?
>
>    We tell the student when 1 hour of credit is left, so this can be less than 7 business days before the charge. There is no notice
>    beforehand when they book the last hours all at once. Clause 10.2(c) asks for 7 business days in some cases. Does it apply to a package
>    that renews when it is used up, and not on a fixed date?

With these two in, change "all five points" to "all seven points".

## 3. HICOACH on card statements

> **Subject:** Please switch on the dynamic descriptor for our account
>
> Hi `[NAME]`,
>
> HiCoach is a Singapore app where students book and pay sports coaches. Our account ID is `[ACCOUNT ID]`.
>
> We'd like a student's card statement to say HICOACH. We already send that word with every payment, in the field "descriptor". Your
> documentation says that our registered business name shows until the dynamic descriptor is switched on.
>
> Please switch it on for our account. When it's done, could you tell me exactly what a student will see on the statement?
>
> Thank you,
> `[YOUR NAME]`
> HiCoach

## 4. Apple Pay, Google Pay and PayNow on hicoach.app

> **Subject:** Is our account ready for Apple Pay, Google Pay and PayNow?
>
> Hi `[NAME]`,
>
> HiCoach is a Singapore app where students book and pay sports coaches. Our account ID is `[ACCOUNT ID]`.
>
> Students will pay on our website, `https://hicoach.app`. Next to cards we'd like to offer Apple Pay, Google Pay and PayNow there.
> Is our account ready for all three, with hicoach.app as the website you hold for us? If something is missing, please tell me what.
>
> I'll add the website's address for Apple Pay myself, under Payments, when our new payment pages are online.
>
> Thank you,
> `[YOUR NAME]`
> HiCoach

## 5. What the card form sends from an Android phone

> **Subject:** Google Play's Data safety form: what your Android card form collects
>
> Hi `[NAME]`,
>
> HiCoach is a Singapore app where students book and pay sports coaches. Our account ID is `[ACCOUNT ID]`.
>
> Our Android app shows your card screen, from your Flutter package airwallex_payment_flutter 0.4.0, with your Android library 6.11.0.
> Google Play asks us to say what data the app collects, also through your library. You have a page about this for iPhones. Is there one
> for Android?
>
> If not, could you answer four questions?
>
> 1. Which of Google's data types does the library collect? From its code we expect "Device or other IDs" and "App interactions".
> 2. When something goes wrong, it sends you an error. Does that count as "Crash logs", as "Diagnostics", or as neither?
> 3. Is each of them used for "Analytics", for "Fraud prevention, security and compliance", or for both?
> 4. Do you handle all of it only for us, as our service provider, or also for purposes of your own?
>
> Thank you,
> `[YOUR NAME]`
> HiCoach

## Where the facts come from

Read on 23 Dec 2026 on Airwallex's own pages: its [Singapore fee schedule](https://www.airwallex.com/en-sg/terms/fee-schedule)
("last updated 1 December 2026"), [where the account ID is](https://www.airwallex.com/docs/developer-tools/api/manage-api-keys) and
[Apple Pay](https://www.airwallex.com/docs/payments/payment-methods/global/apple-pay/enable-apple-pay). That the registered name shows
until the dynamic descriptor is on, and that support or an account manager switches it on, comes from extracts of its
[page on cards](https://airwallex.com/docs/payments__global__cards) in a search engine. The help centre's two addresses also come from
there and weren't opened.

Points 6 and 7 of email 2 come from Airwallex's [Acceptable Use Policy](https://www.airwallex.com/en-sg/terms/acceptable-use-policy) (last
updated 19 May 2025) and [Payments Terms](https://www.airwallex.com/en-sg/terms/payments-terms) (last updated 12 August 2026) for Singapore, read
on 25 Dec 2026.

From you, in `docs/requirements.md`: 3.3% + S$0.50 (10 Dec), 1% + S$0.50 for PayNow (11 Dec), and what Airwallex told you on 7 and
11 Dec. The fee schedule doesn't list PayNow.
