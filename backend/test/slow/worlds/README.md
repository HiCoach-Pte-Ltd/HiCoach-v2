# Worlds: does a cent go missing?

A made-up HiCoach lives for weeks, day by day in Singapore time. Coaches, students and parents press at random what the
app lets them press, through the same addresses the app calls. Staff act through the services behind the admin pages.
The scheduled jobs run at their own times. Airwallex is a stand-in that keeps its own books. The same seed number makes
the same people. Nobody in it is real, and nothing outside this machine is asked.

Run it before every release that changes money: each world with two seeds not used before. `real_size` is for a change to the scheduled jobs: one seed is enough.

## Run it

Once, a database of its own. Every table in it is emptied at each start, so its name must begin with `hicoach_sim`.
After a new migration, load it again. In `backend/`:

```
createdb hicoach_sim
RAILS_ENV=test DATABASE_URL=postgresql:///hicoach_sim bin/rails db:schema:load
```

Then a world and a seed number:

```
ruby test/slow/worlds/run.rb usual 1
```

| World | What it is | About |
|---|---|---|
| `usual` | 3 weeks, 3 coaches, 30 students, with far more than usual going wrong: cards refused, disputes, rain, no-shows, two presses at once, Airwallex down, answers lost | 10 min |
| `rain` | `usual`, with weather in many more lessons, three of one student on one day among them, and cards that say no more often. Also more of what is rare: students who report rain or a missing coach in a class, lowered prices, and refunds made at Airwallex for a bank's enquiry | 12 min |
| `classes` | `usual`, with many more group classes, reports that the coach didn't come to one, and disagreements about one place in it that staff decide | 12 min |
| `meeting` | 3 weeks, 6 coaches, 60 students. Most lessons are taught, it rains a lot, coaches are removed, and the jobs that hold and take money run at the same moment as what the same people do about the same lesson: a package bought, rain, a cancellation, a debt paid (`meet.rb`) | 20 min |
| `jobs_off` | `usual`, with the server's jobs off for about a day, every 3 days, more classes with too few students, and cards that stop working | 10 min |
| `first_month` | The 30 days after the move. A made-up old app goes through the real import, fill forward, card list and check. One moved card in four is refused at first, and coaches ask for their money every week | 13 min |
| `year_end` | 38 days over New Year with a second parent for many children, a fee change, a coach removed and taken back, and the yearly statements | 45 min |
| `whole_year` | 60 weeks in one go, from January 2027, with few people: 52-week credit that ends and its notices, credit that staff give more time, packages that renew by themselves, a price change, cards that expire, a coach away for six weeks, children who turn 18, the bank taking money back up to 180 days later, and two years' statements | 3 to 4 hours |
| `holidays` | `usual`, with credit that runs out within a week. Coaches set a holiday over a weekly lesson and take it off after the credit's last day; meanwhile its credit pays for other lessons, comes back for 4 weeks (M158) and is booked again. For a change to credit, holidays or "Charge it after all" | 12 min |
| `failing_database` | `usual`, while the database fails in the jobs | 10 min |
| `landing` | `usual`, with people and faults the other worlds hardly ever bring together: staff stop the cards for a day and a half while students without a card have lessons (M239), a charge whose answer is lost as the coach is reported missing (M240), lesson links anyone can open and a coach who moves the lesson (M242), a second card in the middle of a payment (M243), disputes of money HiCoach still holds (M250), and "Buy another?" answered twice or late (M257, M258) | 28 min, 4 at once |
| `landing_classes` | `landing`, with many more group classes | 30 min, 4 at once |
| `rare_money` | 40 days in which the rare money is certain to come: HiCoach makes up a refund that was too much, for a lesson and for a place in a class, and the bank then takes the payment (M140, M265); a weekly lesson whose hold fails 3 times; a dispute taken and won before HiCoach hears of it; credit with more time that ends unused; accounts closed with credit left (M60); automatic renewal off and on again (M263). Each story has people of its own and is compared to the cent (`rare_money.rb`) | 20 min |
| `old_screens` | 28 days in which people keep a screen open while the world changes behind it (a lesson moved, a price raised, free cancelling over, another card), and then press. A press must do what the screen said, or nothing (`old_screens.rb`) | 15 min, 4 at once |
| `early_money` | 28 days in which the bank takes money that was only to be held, for lessons a coach sent and lessons a student asked for. Then the lesson doesn't go ahead: declined, taken back, turned down, or days off. What each screen said about the money is compared with what became of it (`early_money.rb`) | 15 min, 4 at once |
| `real_size` | 58 coaches and 1,500 students with a year behind them (57,000 lessons), then one usual week, with the clock of every job | 65 min |

Two at the same time need two databases: `DATABASE_URL=postgresql:///hicoach_sim_2 ruby ...`. Any setting can be changed
in front of the line, for example `DAYS=183 COACHES=10 STUDENTS=100 STORM=0` for half a year (hours).
`EARLY=1` has the bank take card money for classes before they are held. With `REFUND_FAILS=0.6` as well, the bank turns down 6 of 10
refunds, and more students dispute a payment that HiCoach still holds a part of. Run both with `classes` for a change to disputes or refunds.
`REFUND_LATE=1` beside `REFUND_FAILS` lets refunds fail days later, gives some payments a second dispute, and has staff settle by hand what didn't
go back. `CARDS_STOPPED=1` closes HiCoach from 10 am to 10 pm halfway (or for `STOP_HOURS`) and stops every card. `meeting` has the most lessons waiting then.

`CLOSERS=1` has many more students close their account, some with unused credit, which they give up (`GIVEN UP` at the end).

## What it compares

Each evening, and at the end after 10 quiet days with every Airwallex answer arriving:

- what Airwallex held, took, gave back and sent to coaches against HiCoach's records, payment by payment
- what each lesson, class and package should cost, and what the coach should get. `oracle.rb` works these out from
  `docs/requirements.md` and never asks the services
- credit: never more used than there is, and all of it accounted for. For each package, no more minutes taught, booked,
  paid back or left to book with than were paid for, however often its hours came back. One that came back for 4 weeks
  goes back as money once the coach is gone (M246). The credit for weather comes
  once, when its lesson is paid
- what staff read before they press "Charge it after all" against what the lesson then has
- nobody owes for a lesson their working card was never asked for. Some lessons with a distance charge paid early are missed
  by the coach and charged after all, once the student has bought more credit
- `asks.rb`: nobody is asked for a card twice in one day for the same lesson, or with a card that works, and nobody who needs
  one is forgotten. Credit that ends soon is told once, and emailed only when it came from the old app. One yes to
  "Buy another?" never pays for two packages, nor does a yes from an old page
- the wallet, Home, Earnings, the statements and the staff's pages against each other
- nothing waits for ever, nobody pays twice, and no job or page failed
- `first_month` also: nothing is held, taken, owed or used up for a lesson the old app had charged, and each student's
  credit is what the old app had. Parents take over the sign-ins of children, some by pressing twice at once: the
  lessons, credit, cards and payments stay the same, and the old email and password no longer open the account

## Reading the end

- `=== seed` counts what happened. Look at how many lessons were taught: a world that cancels them all proves little.
  Any line after it with a date is something wrong, and the run ends with an error.
- `RAIN` counts the lessons weather stopped or called off, by whether their money came.
- `RULES` counts how often the rarer rules were at work. A check that met nothing proves nothing: take another seed.
- `TAUGHT` says how many lessons were taught, and how those were paid, and warns when hardly any were. `meeting` is
  the world for the charge at a lesson's end.
- `RARE` (`rare_money`) has a line for each story: what the card paid, what went back, and what the coach has. A story that
  stopped halfway is a finding.
- `OLD` (`old_screens`) has a line for each screen and each change: how often the press did what was shown, did nothing, or did
  something else. Something else is a finding, told once for each kind. `OLD never met` names the pairs this seed didn't reach.
- `MONEY` (`early_money`) counts, for each screen, what it said about the money, what became of it, and whether the student is told of
  the credit. `late` is money taken after the lesson was called off (M277, open): counted, never a finding.
- `M277` (`early_money`) counts how a student who approved at the bank only after the lesson was called off hears that the money was
  taken: by a notice, by an email, on the page after the bank, or only on the lesson's page.
- `CLOSE` has pairs, Airwallex's sum and HiCoach's: `taken 5767274/5767274`, in cents. The two must be equal.
- The whole story is in `tmp/worlds/seed-<number>-<world>.log`. Search it for the lesson's or the person's name.
- A finding can be the check's own mistake. Decide by `docs/requirements.md`, then write the smallest story as a normal test.
- `SERIAL=1` lets nobody press at the same moment, so that a seed tells the same story again to the letter.
  Not in `meeting`: there the same seed meets at other moments each time, so run several.
- `PLANT=1` with `first_month` or `year_end` plants two mistakes. The run must find them.

A rule that changes in the spec must be changed in `oracle.rb` too, or the run reports the new rule as wrong.

## How long the jobs take (`real_size`)

The table `JOB` has each job's usual and slowest run in seconds, its questions to the database and its calls to Airwallex.
`with bank` adds 0.8 s for each call, a guess (`WAIT=2` for another). A job that runs every 5 minutes should stay well
under 300. The seconds are this machine's, not Cloud Run's, and no job waits for another one here.

## What it doesn't cover

The real Airwallex, PayNow, whether the amount on the screen is the one that is charged, the words, and the phone apps.
