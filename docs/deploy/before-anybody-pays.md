# Before anybody pays

For Joshua. One page with what has to be right before a real card is charged and before a real payout leaves. The steps themselves, with every click, are in the
pages named here. Their order is the table at the top of [joshua-steps.md](joshua-steps.md).

**The first real payment can come before the night.** Once the live server's jobs are on and a real coach shows in Find a coach ([live.md](live.md), step 6), a store's
reviewer or a stranger with a Singapore card can book that coach. HiCoach then charges the card for real. So part 1 comes before that step, not before the night.

## 1. Before the jobs go on (row 17)

| | What | Who | How you see that it is right | Where |
|---|---|---|---|---|
| 1 | Airwallex has approved the real account, for the business and for taking payments | Joshua | **Payments** in Airwallex no longer says "Get started" | `joshua-steps.md`, Q, step 1 |
| 2 | Airwallex's **written** yes to how HiCoach takes and pays out money | Joshua | Neil's email. Keep it | [airwallex-emails.md](airwallex-emails.md), 2 |
| 3 | The answers about costs, and about HICOACH on card statements | Joshua | Two answers by email, passed on to Claude without the account ID | The same page, 1 and 3 |
| 4 | Nobody is charged twice when an answer from Airwallex gets lost | Joshua pastes, Claude reads | "All 6 are right. Nothing more to do." | `joshua-steps.md`, C2 |
| 4b | The rest of what only the real Airwallex can tell us, above all a payout that is sent back, a bank's enquiry and a dispute | Joshua: one paste and a few clicks on the test site, about 45 minutes, and a second paste later. Claude reads | "ALL RIGHT", and Claude has read the answers | [airwallex-tries.md](airwallex-tries.md) |
| 5 | The real key has its six boxes, and the real webhook's key is in | Joshua | `bash live.sh check` has no `RED`, and says "Airwallex's keys are there" and "The webhook's key is there". It can't see a forgotten box | `joshua-steps.md`, U. `live.md`, steps 1 and 4 |
| 6 | The rehearsal's people are emptied from the live server. With the jobs on, they would get emails | Joshua, with Claude | "v2 is empty." | [cutover.md](cutover.md), "The rehearsal, in clicks", line 10 |
| 7 | Amazon lets HiCoach write to everybody, and takes its emails | Joshua | More than 200 emails a day, "AMAZON TOOK BOTH", the test email in your inbox, and Amazon's message about the other one at hello@hicoach.app | `joshua-steps.md`, V, steps 1 to 3, and V2 |

## 2. Before a stranger can find a coach (rows 17 and 18)

The coach who helps joins now, and turns **Show me in Find a coach** off in the app's Settings before adding weekly hours. You book them through their own link.

| | What | Who | How you see that it is right | Where |
|---|---|---|---|---|
| 8 | The jobs run | Joshua | <https://api.hicoach.app/up/jobs> says "Jobs are running." | `live.md`, step 6, item 2 |
| 9 | HiCoach can ask Airwallex | Joshua | **Payouts** in the admin panel says "Airwallex has S$... available." | `joshua-steps.md`, U |
| 10 | An email arrives | Joshua | The code after "Forgot password?" is in the inbox | `live.md`, step 6, item 5 |
| 11 | You and a second person hear when something breaks | Joshua | `bash live.sh check` says "All six alerts are there", and one alert reached you | `live.md`, step 7 |
| 12 | Your own card is held for a lesson and then let go | Joshua, and the coach who helps | The payment is in Airwallex's dashboard, and cancelled there within 10 minutes of taking the request back | `joshua-steps.md`, S, try 6 |

**All of 8 to 12 right?** Then the coach turns **Show me in Find a coach** on (`live.md`, step 6, item 4).

**One isn't right?** Keep that switch off, turn the jobs `off` and tell Claude. With the jobs off a booking still holds a card, and nothing lets it go
(`live.md`, "What works while the jobs are off").

## 3. Before the first payout (rows 18 and 28)

| | What | Who | How you see that it is right | Where |
|---|---|---|---|---|
| 13 | Enough money in Airwallex. For the test payout: the test lesson ends by Tuesday, or you send the money to Airwallex on the Thursday. For the first Sunday after the night: look by the Thursday before | Joshua | **Payouts** shows no red line about the balance | `joshua-steps.md`, "Money for the first payouts" |
| 14 | One real payout to the coach who helps, before the night | Joshua, who approves it | The row on **Payouts** says "Paid", and the coach sees the money | `joshua-steps.md`, S, try 7 |

## What can wait

Cards work without these: PayNow, Apple Pay, Google Pay, the cards from the old app, the coaches' photos, crash reports, Google Calendar and Apple's key for
closed accounts.

**Not checked:** nobody has seen Airwallex's, Amazon's or Google's screens for this, and the live server doesn't exist yet. This page gathers what the other pages say
(24 Dec 2026). If one of them says something else, tell Claude.
