# Cutover night: moving v1's data into v2

The order of work on the night v2 replaces v1, for the data only. The whole plan (stores, the money
switch, the weeks before and after) is "Cutover plan" in `docs/requirements.md`. What v1 must stop
doing, and why, is "Cutover night: what to stop, in what order" in `docs/migration/v1-findings.md`,
section 5. The import itself is `docs/superpowers/plans/2026-12-12-v1-import.md`.
What Joshua does before and after the night is in one table at the top of `joshua-steps.md`.

**The point of no return: until the old app's card holds are released (step 9), the old app can be opened again as if nothing had
happened, and once v2 is released in the stores, a little later in step 9, there is no way back.** What lies between is in "Going back".
Empty v2 before the old app opens ("If it is a no-go").

**Walked once from start to end, on made-up data (23 Dec 2026).** Claude ran every v2 command of the night in this page's order on its
own machine, then a no-go, then the first two days. Nothing touched v1, Google Cloud or Airwallex.

**Walked again on 24 Dec 2026**, with only this page and `live.md` in hand: every command as it is written, a card held and taken back, the
"Go", then back from there and the whole night a second time, with the same numbers. The times are in "How long each step took".
**And on 26 Dec 2026**, with the code of that morning: the commands of steps 4 to 9, the jobs on, "If it is a no-go", and all of it a
second time. Every line they printed is still what this page says, and both checks gave the same numbers.

**Rehearsed once for real, for the commands of steps 6 to 8.** On 21 and 22 Dec 2026 Joshua ran the import, the
fill forward and the check on a real copy of v1 (the snapshot of 17 Dec), and every number passed ("The
first rehearsal", below). The rest of the night has not been rehearsed: stopping v1, taking the final
copy, files, saved cards, and the sign-ins and payments a person tries at the end.

**The live v2 on Google Cloud does not exist yet.** How it is made, and the exact pastes for the live site that go with the
steps below, are drafted in `docs/deploy/live.md`. None of it has been run. Claude never changes v1 and never deploys: the v1 steps are Joshua's, or a person he names.

## Have beside you on the night

**One command says whether everything is there. Run it a week before, and again the evening before.** In Cloud Shell:

```sh
curl -fsSL https://raw.githubusercontent.com/HiCoach-Pte-Ltd/HiCoach-v2/main/deploy/live/setup.sh -o live.sh
curl -fsSL https://raw.githubusercontent.com/HiCoach-Pte-Ltd/HiCoach-v2/main/deploy/rehearsal/setup.sh -o rehearsal.sh
bash live.sh ready
```

If a line says `404`, the repository is private by now: `live.md`, step 1, and `joshua-steps.md`, "Three things that come back in many steps", say how to get the two scripts then.

It takes about a minute **(a guess)**, changes nothing and shows no key. Each line starts with one of three words:

- **ready**: it is there. One of these lines is the version for your paper.
- **MISSING**: what isn't there, and what to do. All of them stand together at the end, under "NOT READY".
- **look**: only you can see it, such as the stores' yes, the announcement or who is awake. It says where to look.

The last line is "READY" only when nothing is missing. Don't begin the night without it. If something is missing that you can't put right, send
Claude the list: another night costs nothing. **Tried on 23 Dec 2026 against a stand-in for Google Cloud, not the real one:** each thing was
taken away once, and each question to Google got no answer once. A week before, it can still call the place for the old app's last copy MISSING: that is made the day before.

Each is an answer you can't find at 2 am. Get them the day before, except where it says otherwise.

| What | Where it comes from |
|---|---|
| **The version**, on paper: 40 letters and numbers. You type the same one each time you press Live that night. It must not be older than the version the app in the stores was built from. **Write the date beside it and keep the paper:** after the opening night nobody goes back further than this version (`bad-days.md`, "A release goes wrong") | `bash live.sh ready` prints it: "The version that is live." It is also on GitHub: **Actions → Live** → the newest green run → the summary, "Version:" |
| The script `rehearsal.sh`, fetched new **that day**. An older one can stop at every `live import` with "Not understood: ." | `joshua-steps.md`, "Three things that come back in many steps" |
| `bash rehearsal.sh live setup`, done the day before, and its key with Claude | `live.md`, "The night" |
| Whoever stops the old app, awake, with a phone number and with their own list of what to press | You. The list is their answer to "Number 1, to send" (`joshua-steps.md`, S) |
| Claude's login at Amazon, with an end date after the night, and your sign-in there to switch its key on. Without it nobody can take the last copy | `joshua-steps.md`, H, "The key has an end date" |
| The two values of the photos' key, if the photos move | `joshua-steps.md`, R |
| A coach who knows that you will ask them for a lesson and take it back, and your own sign-in from the old app with its card, for the one real card | Step 7 |
| Both stores' yes, with the release held | `joshua-steps.md`, O |
| Claude's word that Amazon's email limit is enough. At 200 a day moved people get no sign-in code | `joshua-steps.md`, V, steps 1 to 3 |
| The test app at an address of its own. Without it the last step, coach.hicoach.app, stops red | `staging.md`, step 2 |
| Paper, for the old app's holds and for anybody who joined | Step 9, and "If it is a no-go", step 3 |
| The hours at which you call it off, and an alarm for each | "The hours of the night" |
| A computer on its charger, signed in to Google, GitHub, both stores, the admin panel, Airwallex and Amazon, and the phone that gets their codes | Sign in to each one the evening before |
| This page, `live.md`, `releases.md`, and section 5 of `docs/migration/v1-findings.md`, saved on that computer or printed | GitHub. They can be hard to reach once the repository is private |
| The name of the old app's update setting in Firebase, and its value today, on paper | "The old app asks for the update", under step 9b. Whoever runs v1 has to say (Q76) |
| **On the night itself:** the block of download addresses for the last copy. It works for one hour, so ask for it when you are ready to paste it. Too late? Ask for a new one: the copy itself is still there | Claude, once the copy is uploaded |

The numbers after `import empty` (`rows=`, `people=`, `settled=`) can't be prepared: the refusal itself names them.

## The night on one page

**Only for the night itself.** Its first row stops the old app. A rehearsal has its own list: "The rehearsal, in clicks", below.

Your part needs your sign-in at Google, GitHub and the stores, which Claude doesn't have, and "go" is your word. Claude reads what each command prints.

The details are under the same step numbers in "The night, in order". Commands that start with `live` are typed as
`bash rehearsal.sh live ...` in Cloud Shell. After each one, paste to Claude what it printed, and wait for the answer.

"About how long" is Google's time from the first rehearsal where it is marked **G**. The rest is from Claude's machine on
23 Dec 2026, with a made-up v1 of the real one's size ("How long each step took"): expect Google to be slower, because it
also has to start the job each time.

| Step | Who | Command | About how long | What you should see | Stop if |
|---|---|---|---|---|---|
| Before step 1 | Joshua | On a phone with Wi-Fi off: `https://hicoach.app/home`, `https://api.hicoach.app/up`, `https://admin.hicoach.app` | 1 minute | All three open, with no warning | One doesn't. **Don't begin** ("If something is wrong at a step") |
| 1. The old app stops | Joshua, or whoever runs v1 | In v1: the findings, section 5, steps 1 to 5 | Up to an hour: the last lesson's charge comes 30 minutes after it starts **(not measured)** | No lesson that has started is waiting for its charge | A charge or the payout fails |
| 2. A new snapshot of the old app's database | Whoever runs v1 | At Amazon, **after** step 1: "The night, in order", step 2. Write down the minute it was started: that is the minute the copy began. Then v1's database read-only, and its Stripe webhook off (the findings, section 5, steps 6 and 7) | Not measured | The snapshot says "Available" | It fails. Take it again |
| 2. The last copy | Joshua, then Claude | Switch Claude's key at Amazon on (`joshua-steps.md`, H, step 1) and tell Claude the minute. Claude copies that snapshot and locks the file | 13 minutes on 12 Dec, from a snapshot that was there already | Download addresses, and the snapshot's time from Claude | The snapshot is older than step 1 |
| 3. v2's jobs off | Joshua | The release workflow, jobs `off`, the version typed | Not measured | `api.hicoach.app/up/jobs`: "Jobs are not running." | It says they are running |
| 4. Load the copy | Joshua | `live load`. Claude's key at Amazon stays on: a second try needs it | 5 min 32 s **G** | "Loaded." and counts | STOPPED |
| 5. Close v2 | Joshua | Admin panel, **Close HiCoach**, with "Nobody can sign in either" ticked | 1 minute | "HiCoach is closed." | The page isn't there. Don't empty: "If something is wrong at a step" |
| 5. Empty v2 | Joshua | `live import empty`, then `bash live.sh staff` | 5 to 8 s, and the backup before it (a few minutes on Google) | "v2 is empty." Nobody can open the admin panel until `bash live.sh staff` is done | It refuses. Deal with what it names first: "If it is a no-go", step 3 |
| 6. The import | Joshua | `live import dry`, then `write` | 32 s, then 45 s **G** | The four numbers you noted in step 2. Counts for every table, "written to v2" | "stopped and nothing was written" |
| 7. The weeks ahead | Joshua | `live import fill-dry`, then `fill` | 26 s, then 28 s **G** | "written to v2" and how many lessons | It stops |
| 7. The saved cards | Joshua | `live import cards-dry`, then `cards-write` | 1 to 6 s each, asking a stand-in for Airwallex. The real one is slower: allow a minute | "cards in Airwallex's list", and in the same line how many were "written to v2": close to the first number | Never stops the night: go on without them |
| 7. One real card | Joshua, and a coach who helps | In v2, by hand | 10 minutes | The price is held, not taken | The bank says no: "If something is wrong at a step" |
| 8. The check | Joshua | `live import check` | 24 s **G** | "Every number passes." | "NO-GO", or any line that starts `NO` |
| 8. The checks by hand | Joshua | Sign-ins, credit, a card | 20 minutes **(a guess)** | Each works | One doesn't: "If something is wrong at a step" |
| 9b. Photos and videos | Joshua | First the files added since the first time (`joshua-steps.md`, R, part 2, item 3). Then `live import files-dry`, then `files-write` | 2 to 5 s each for 36 small files | How many were written | Never stops the night: another day is fine |
| **The last look at the old app** | Whoever runs v1 | The query in "If something is wrong at a step" | A minute **(a guess)** | Every time is before the minute the copy began | One is later |
| **9. Go or no-go** | **Joshua** | | | | |
| 9. The old app's holds | Whoever runs v1 | The findings, section 5, step 8. Write each one down first | 10 minutes: only a few lessons **(a guess)** | No hold left in Stripe for a lesson still to come | Never stops the night: "If something is wrong at a step" |
| 9. v2's jobs on | Joshua | The release workflow, jobs `on`, the version typed | Not measured on Google. The jobs answer within 6 s | "Jobs are running." The first emails go out within 5 minutes | They don't start by the last hour in "The hours of the night" |
| 9. The reviewers | Joshua | `bash live.sh reviewers` | 5 s | "The reviewers' sign-ins are ready" | |
| 9. Open v2 | Joshua | Admin panel, **Close HiCoach**, "Open HiCoach" | 1 minute, once 10 minutes with the jobs on looked right | "HiCoach is open." | A wrong amount, email or cancelled lesson |
| **9. Release v2: the last moment to go back** | Joshua | App Store Connect and Google Play | Hours, for the stores to show it **(not checked)** | The clicks, and Apple's privacy answers with them: `joshua-steps.md`, O, item 10 | Anything looks wrong. There is no way back after this |
| 9c. The old app asks for the update. **Waits for the answer to Q76** | Whoever runs v1, when Joshua says so | "The old app asks for the update", below | Not known | A phone with the old app says that it needs an update | A store doesn't show 2.0.1 on a phone yet. Wait |
| 10. coach.hicoach.app | Joshua | The release workflow, "Publish coach.hicoach.app" ticked, the version typed | Not measured | A student who signs in there lands on hicoach.app/home | hicoach.app/home doesn't open |
| 10. "Find a coach", and the website's sign-in | Joshua | `bash live.sh explore open`, then yes to Claude's pull request (`live.md`, "Step 10") | Some minutes each **(not measured)** | hicoach.app/explore shows the coaches. "Student or parent" opens hicoach.app/home | |
| An hour before the message that HiCoach is open | Joshua | Three servers ready: `live.md`, "When a crowd comes: the opening". Then the message, to 200 people at a time, 5 minutes apart | 2 minutes, then 5 for each group | "Done." | The command fails. Tell Claude first: the message can wait |
| After "Go", or after a no-go: Claude's key at Amazon off | Joshua | Once Claude says that nothing temporary is left there: `joshua-steps.md`, H, step 4 | 2 minutes | "Inactive" beside the key | |
| The next morning: the old app's timed jobs | Whoever runs v1 | The findings, section 5, step 9. Only once v2 is out in both stores | 10 minutes **(a guess)** | None left for a lesson v2 has | |

**No-go:** "If it is a no-go", below. **How far back can you go, and until when:** "Going back", below.

## The hours of the night

Joshua decides. The hours are Claude's sums for a start at 1 am, **not measured (Recommended: Claude's choice, 26 Dec 2026)**. With no fault the jobs
are on at about 3:50 am and HiCoach opens at about 4:05 am ("How long each step took"), so a start at 1 am leaves about ten minutes to spare. An earlier start waits for Joshua's answer (Q97). Try them against the clock in the rehearsal. Write them on paper, and set an alarm for each before step 1.

| At this hour | If you aren't here yet, it is a no-go |
|---|---|
| **2:00 am** | Step 1 is done: the old app has stopped and its last charge and payout went through. From now on there is no time for a second copy either |
| **2:30 am** | "Loaded." (step 4). 2 am is better |
| **3:10 am** | "Every number passes." (step 8). Whoever runs the old app rings Joshua now if they have heard nothing |
| **3:30 am** | The checks by hand and the last look are right, and you said "Go". Only then start on the old app's holds |
| **4:00 am** | "Jobs are running." If the check's last note gives a time, take one hour before that time when it is earlier than 4 am. Write down the earlier of the two at step 8. If it is the note's, "Go" must come half an hour before it, not by 3:30 am. If that has passed already, it is a no-go |
| **4:30 am** | Ten minutes with the jobs on looked right ("Going back"), and "HiCoach is open." |

Later than one of these hours, don't hurry to catch up. Go to "If it is a no-go". Another night costs nothing.

**When Claude doesn't answer.** Wait 15 minutes. Then go on only if the screen shows exactly what "What you should see" says, with no line that you don't
expect. Otherwise wait, until the hour in the table. Step 2 can't go on without Claude at all.

**Whoever runs the old app** is needed for steps 1 and 2, the last look, the holds, **and for the way back: without them nobody can open the old app again.**
They stay awake and by the phone until v2 is released. If they don't answer at the last look: no "Go". Keep ringing.
Who opens the old app if they can't be reached at all is Joshua's to say (Q98). Have that person's number on paper too.

**When you may sleep.**

- **During steps 1 to 8:** if you fall asleep, both apps are closed in the morning, but nothing is lost. If you wake after an hour in the table, it is a no-go, whatever the check said.
- **Before the holds (step 9):** don't start on them unless you can stay for the next half hour. Between the holds and the jobs neither app holds any money for the lessons to come.
- **After the jobs are on:** don't lie down before "HiCoach is open." At 8 am HiCoach asks people to add a card, and while it is closed they can't sign in to do it.
- **After you pressed release in both stores:** sleep. Steps 9c and 10 can wait for the morning. Set an alarm for 7:30 am, before those messages go out, and look at
  `api.hicoach.app/up/jobs`, the inbox of hello@hicoach.app and **Unpaid** in the admin panel.

## Before the night

**A week before: tell people.** Joshua sends the announcement himself, by email from hello@hicoach.app and by WhatsApp
from HiCoach's number, one message for each person. The drafts for coaches and for students and parents, with the
blanks to fill in and what to check first, are in `docs/deploy/announcement.md`. Nothing in v2 sends them.

**Five weeks before: ask for the saved cards.** Stripe and Airwallex need about 4 weeks between them
(`docs/deploy/joshua-steps.md`, Q). What it changes that night:

| | Moved | Not moved |
|---|---|---|
| **Cards** | Step 7 reads Airwallex's list. A student whose card is in it has nothing to do. Send "The card moved" to them and "The card didn't move" to the rest. | Leave the cards out of step 7. Everyone who pays by card adds it again: send "The card didn't move" to all. |
| **Photos and videos** | Coaches keep their photo and intro video. Keep the lines "PHOTOS, moved". | Coaches add both again in the app. Keep the lines "PHOTOS, not moved". |

Neither stops the night. Both can still be done on a later day, and a card or photo someone added in v2 by then stays.

**When Airwallex's list is back: look each card up.** On a server with the live Airwallex keys, well before the night. It
only asks Airwallex, writes nothing and prints counts: how many cards were found, belong to the customer in the list, may
be charged without the person there, have expired, and aren't from Singapore.

```bash
bash rehearsal.sh live cards-lookup
```

The list is put in Google Cloud first, once: `docs/deploy/joshua-steps.md`, Q, step 5.

First compare "rows in the list" with the number of rows Airwallex says it sent, because a list with whole rows missing
looks right in every other way. Then "ready" should be close to that number. If it isn't, send Claude what it printed. The
people who aren't ready are asked for a new card, so the sooner this runs, the sooner they can be told.

**Before the first coach sends a picture of their ID** (D132; "The first eight days", below), Joshua makes sure of three things.
The first is the coach who helps with the one real payout, before the night (`joshua-steps.md`, S, try 7).

- A lawyer or Airwallex has said whether HiCoach may take in and look at a copy of an NRIC to check a payout (Singapore has rules on NRIC
  numbers and copies). Nobody has judged that yet.
- The privacy policy has the sentence about pictures of IDs.
- The privacy forms of both app stores name pictures and government IDs.

Settle these in v1, by hand, in the week before. The import leaves each of them out and counts it,
and `v1:check` fails while v1 still owes a refund.

1. **Bookings v1 still owes a refund on** (`wait_refund`). Refund each in Stripe and clear it in v1's
   admin panel. The count: `SELECT status, is_refund, count(*) FROM bookings WHERE wait_refund GROUP BY 1, 2;`
   (`bash rehearsal.sh counts` runs the findings' count queries on the copy).
2. **Cancellations waiting for an answer** (`cancellation_pending`), **weather requests still open**
   and **hot slots still open**: answer each in v1.
3. **Bookings v1 never finished or cancelled after their end.**
4. **Credit lessons whose wallet has expired or has no expiry date**: a person decides with the
   student.
5. **Transfers still pending for coaches with no Stripe account.**
   **And for every coach:** whoever runs the old app looks in Stripe whether the coaches' payouts really reach their banks. The announcement tells them that
   lessons before the move "are paid out the way they are now". Do this before the announcement goes out.
6. **Weekly lessons the import sets aside** (the report's reasons `next_time_in_the_past`,
   `crosses_8am_singapore`, `slots_not_back_to_back`, `slots_not_readable`, `latest_booking_off_pattern`): check each with its coach. They do not move; the coach books them
   again in v2.
7. **Coaches with no name.** Their page and its address on hicoach.app would be made from the start of their email.
   `v1:check` counts them and prints their v1 coach ids ("coaches moved without a name"): give each a name in v1. It
   also counts everyone else without a name. They need nothing: they read "New student" until they give one in v2.
8. **Packages that don't move.** The import's report counts them under `lesson_packages`, "left out". It gives numbers and no names. If it
   says `hours_outside_2_to_100` or `discount_not_a_whole_percent`, ask Claude which coaches they are, and write to them: "Your package of
   [hours] with [discount]% off didn't move to the new HiCoach. Packages here have 2 to 100 hours and a discount in whole percents. Please
   make a new one under Packages."
   `price_under_its_fee`: the package costs less than HiCoach's fee on it. Ask Claude about that one too.
   **`coach_has_no_rate`**, under `lesson_packages`, `recurring_lessons` or `upcoming bookings`: v1 has no hourly price for that coach that
   HiCoach can use, so these stay behind. Ask Claude which coaches they are, and ask each for their price. Once it is in v1, the next copy brings them over.
9. **Tables the import could not read** (`v1_columns_not_as_expected`, for reviews, favourites and coach tags):
   none of that table moves. Ask Claude to add v1's column name (the import plan, piece 14) and run it again. The coaches'
   line can say `hidden_from_search_v1_columns_not_as_expected`: the coaches move, but every hidden one would show in Find a coach.
10. **The coaches' experience texts.** v1's column names were found on 2 Jan 2027: the dry run on the copy of 17 Dec stopped, wrote
   nothing and named them. What two of the columns hold is still a guess. On the rehearsal, at least a week before the night, run the
   dry run (`docs/deploy/rehearsal.md`) and read the lines under `experiences:`. Send Claude the lines in every case. They show no person.
   - "written" plus "left out" is the number v1 holds (182 on 12 Dec 2026).
   - `kind_not_playing_or_coaching` should not be there. If it is, v1 calls the two kinds something else, and those texts would come
     under "Experience:". A line such as `kind_2` says what v1 calls them, when two coaches or more have that word.
   - `owner_not_a_coach` should not be there, and `coach_not_moved` should be small. If not, the texts stay behind, and `v1:check` says
     `ok` all the same, because each was left out for a reason.
   - A high `no_text` means the wrong column was read.
   - After the real run on the rehearsal, `v1:check` has a line for these texts that must say `ok`. Then open the page of
     one coach who had such a text and read "About".

A dry run of the import on a fresh copy (`docs/deploy/rehearsal.md`) prints all of these counts.

**Then find each student whose credit won't move, and write to them.** A student keeps credit in v1 with a coach who closed
their account, or with no expiry date. It isn't in v2 after the move, and nothing tells the student. Do it twice.

**First in the rehearsal on the live server** ("The rehearsal, in clicks", line 8, below), because there you can open each person at `https://admin.hicoach.app`:

```bash
bash rehearsal.sh live import credit
```

**Again within a week of the night**, on the rehearsal site with a fresh copy, after its import (`docs/deploy/rehearsal.md`, "Running the import", step 6). Only
the lines that are new since the first time, or whose hours changed, need anything:

```bash
bash rehearsal.sh import credit
```

Each line is one balance, the most hours first, for example "6 h, coach_not_moved: v2 login 5ffff91d-..., v1 student ...,
v1 coach ...". It gives ids and no names, because Google keeps what it prints in its log.

Under the balances is a second list: what v1 had taken, credit or card money, for lessons it hasn't finished and that don't move.
`cancellation_pending_in_v1`, `weather_request_open`, `hot_slot_open`, `still_open_after_its_end` and
`credit_lesson_with_no_usable_wallet`: settle those in v1, as items 2 to 4 above say. `coach_not_moved`, `student_not_moved` and
`account_switched_off`: step 3 below goes for `coach_not_moved`. For the other two, ask Joshua for each person.
Any other reason there, such as `coach_has_no_rate`, `no_start_time` or `no_length`: send Claude the line.

1. **In the rehearsal on the live server, before its line 10 empties it:** open the student in the admin panel: Students, any student, then put the v2 login
   id in the address in place of the one that is there. Write down their name, email and phone number, which are the real ones there.
   **The second time that doesn't work:** the rehearsal site's admin panel shows their name only, because the copy holds no real email or number. Whoever runs v1 looks the student up there by the "v1 student" id
   in the line. The same for "not in v2", at any time: that student's own account doesn't move.
2. `expired_in_v1` needs nothing: v1 had ended that credit too.
3. The others are written to before the night. **Joshua's answer to M139, 24 Dec 2026: it is paid back by hand before the move.** Nothing
   does it by itself. Example: 6 hours at S$80 is S$480.
4. Keep the names out of this repository, pull requests and the chat with Claude. The ids and hours are fine.

**Each coach's statement of what they earned in the old app** (Q14). It doesn't move, so their Earnings page
starts at nothing. This makes one PDF for each coach, with a page for each year: what students paid, HiCoach's fee and what the
coach received. It reads the copy of v1, needs no import and sends nothing. **The night doesn't wait for it.** Not run for real yet.

*A week or more before the night*, in the rehearsal on the live server ("The rehearsal, in clicks", line 8, below). It prints counts and v1's payment ids, and writes nothing:

```bash
bash rehearsal.sh live import statements-dry
```

(On the separate rehearsal site it is `bash rehearsal.sh import statements-dry`, after `bash rehearsal.sh site`, which gives that site today's code.)

1. **Refunds.** v1 doesn't record whether the coach's part was taken back. Each one is printed: look it up in Stripe. The statement
   says how many aren't in it, each year on its own page.
2. **Unclear payments.** A coach with one gets no statement until somebody has looked. A payment that names two coaches holds both.
   A coach whose money is all still owed or given back gets none either, and is counted. Send Claude the line, not the name.

*After the night*, on the final copy, so that the last lessons are in. The jobs may be on. **Do it before `bash rehearsal.sh live remove`**, which takes the copy away:

3. The same counts once more, then the PDFs. The second asks you to type `WRITE STATEMENTS`:

   ```bash
   bash rehearsal.sh live import statements-dry
   ```

   ```bash
   bash rehearsal.sh live import statements-write
   ```

   What you should see: "Written to the folder. Nobody was sent one." and a web address. Behind it is a private folder in Google Cloud, `hicoach-live-v1-statements`.
   Only people with access to the live project can open it. Each PDF is named after the email address it is for. If it says that a statement couldn't be written, send Claude the line.
4. Fetch them all to your computer as one zip file:

   ```bash
   rm -rf ~/statements ~/statements.zip && mkdir ~/statements && gcloud storage cp 'gs://hicoach-live-v1-statements/*' ~/statements/ && python3 -m zipfile -c ~/statements.zip ~/statements/ && cloudshell download ~/statements.zip
   ```

   Your browser asks to download it **(not checked)**. This paste shows the coaches' email addresses, so don't send Claude what it prints. Then take the copies out of Cloud Shell: `rm -r ~/statements ~/statements.zip`.
5. Compare one coach's total with Stripe before any is sent. Then send each coach their own, by email.
6. Once each coach has theirs, delete the zip file and the PDFs on your own computer, older downloads too. Then the folder: `gcloud storage rm -r gs://hicoach-live-v1-statements`. Forgotten, Google deletes the PDFs
   after 30 days. They hold real names and money: never in the repository or a chat.

Something wrong in one? Run step 3 again: it deletes the PDFs there and makes new ones. Then step 4 again, and throw the earlier download away.

Three things on the live server can be switched on before the night or on any later day. None of them stops it:

- **Apple Pay, Google Pay and PayNow**: `live.md`, step 6, item 6. Cards work without them.
- **Crash reports**: `joshua-steps.md`, N, once the privacy policy says so. Without them a live error is only in the server's log.
- **Apple's key for closed accounts**: `joshua-steps.md`, P. Without it accounts close as before, and HiCoach stays on the person's list at Apple.

## What nobody has tried yet

As of 23 Dec 2026. v2's side of the night was walked on made-up data, and the import also ran on a real copy. This is what is
left, the biggest unknown first. The clicks are in `joshua-steps.md` under the letter given.

| | What | Who can try it | When at the latest | If it goes wrong |
|---|---|---|---|---|
| 1 | **The moved cards**: whether Airwallex may charge them without the student there | Joshua asks Stripe and Airwallex (Q), then Claude reads what `live cards-lookup` counts | Ask 5 weeks before the night. Look the cards up as soon as the list is back | The night goes on without cards: leave them out of step 7. Everybody who pays by card adds it again, and gets "The card didn't move" |
| 2 | **Every `live` command on Google Cloud**, with a new copy and today's code | Joshua, with Claude. The clicks are in "The rehearsal, in clicks", under this table | A week before the night, so that a fault can be repaired and tried again | Nobody's data is touched: the old app is only copied. Claude repairs it, and the rehearsal runs again |
| 3 | **The live server itself**, which isn't made yet | Joshua: `live.md`, steps 1 to 6 | Before number 2, and before 4 to 8 | It can be taken away and made again (`live.md`, "Taking it away again") as long as nobody has used it |
| 4 | **The jobs on, off and on again; going back a version; putting back a backup** | Joshua (S, rows 4 and 5; `live.md`, step 8) | Before the night, with no moved people in it | Don't set the date of the night. A no-go and a serious fault both need these |
| 5 | **Opening the old app again** after it was stopped | Joshua names the evening (he said yes on 24 Dec, Q35; S, row 1), whoever runs v1 does it | A week before the night | Without a try, call a no-go early: how long it takes is a guess. If it doesn't open on the night, nobody has an app until it is repaired: write to everybody ("If it is a no-go", step 6) |
| 6 | **Stopping the old app**: the last charges, the last payout, its timed jobs | Whoever runs v1 | Can't be tried without doing it. It is timed on the night | Stop at step 1 and open the old app again. Nothing has moved yet |
| 7 | **One real card, held, cancelled, then charged** | Joshua, and a coach who helps (S, row 6) | Before the night, once the real Airwallex account is approved and it has said yes in writing (J) | No go. Without cards nobody can pay for a lesson |
| 8 | **One real payout** | The same two (S, row 7), once Airwallex has said yes in writing (J) | On a Sunday before the night, never on it (Q36) | Coaches' money stays in HiCoach's account at Airwallex, and shows in their wallet. Approve no payout, tell the coaches, and ask Airwallex |
| 9 | **Emails, and pushes to real phones**, from the live server | Joshua, with the test build (A) | Before the night: people who sign in with a moved account need the code from an email | No go without emails. Without pushes the night can go on: the notices are in the app, and the urgent ones go by email |
| 10 | **A moved Google or Apple account signing in** | One real person who has one, on the night (step 9), once the jobs are on: the code comes by email, and none goes out before. HiCoach is still closed then, so their email has to be under "Let these people in" (step 5) | Step 9 of the night, before the release | "Forgot password?" doesn't help them: such an account has no password. If it is one person, Claude looks at that account. If nobody can sign in that way, it is a no-go |
| 11 | **The new app put over the old one on a phone**: whether it opens, and asks to sign in again | Joshua, on a phone that still has the old app (A, "The try over the old app") | With the first test build, and before the store release (O) | Don't release. People can use hicoach.app in a browser meanwhile |
| 12 | **The coaches' real photos and videos** | Joshua, with the read-only key (R) | Any day, also after the night | Nothing stops. The coach adds them again |
| 13 | **How long the stores take** to show the new version | Nobody: only the release shows it | | People can use hicoach.app in a browser from the "Go" on. Say so in the message that goes out |

### The rehearsal, in clicks

**The old app isn't touched. It stays open, and nobody who uses it notices anything.** The rehearsal reads a copy of its data. It is number 2 above, and
nobody runs it before Joshua asks for it.

Run only what is in this table, from top to bottom. **Not in a rehearsal:** steps 1 and 2 (they stop the old app), the one real card, the last look, step 9
(it releases the old app's holds, turns the jobs on and releases v2) and step 10.

Before you start: `https://api.hicoach.app/up/jobs` says "Jobs are not running." If it says that they run, stop: with moved people in it, they would send real emails.

| | On the live server, in Cloud Shell | What you should see |
|---|---|---|
| 1 | `bash rehearsal.sh live setup` | A block that starts `BEGIN PGP PUBLIC KEY BLOCK`. Paste it to Claude: it can only lock a file |
| 2 | The new copy: `joshua-steps.md`, H, steps 1 and 2. Claude locks it with the key from line 1 | Download addresses. They work for one hour |
| 3 | `bash rehearsal.sh live load` | "Loaded." and counts. Once Claude says that nothing temporary is left at Amazon, switch the key off: H, step 4 |
| 4 | `bash rehearsal.sh live import empty`, then `bash live.sh staff` | "v2 is empty." |
| 5 | `bash rehearsal.sh live import dry`, then the same with `write` | Counts for every table, then "written to v2" |
| 6 | `bash rehearsal.sh live import fill-dry`, then `fill` | "written to v2" and how many lessons |
| 7 | Only if Airwallex's list is there: `bash rehearsal.sh live import cards-dry`, then `cards-write` | The number written |
| 8 | `bash rehearsal.sh live import check`, then `bash rehearsal.sh live import credit`, then `bash rehearsal.sh live import statements-dry` | "Every number passes." While v1 still owes somebody a refund it says "NO-GO", with one line that starts `NO`: "bookings v1 still owes a refund on". Settle those before the night. Then whose credit doesn't move, and the counts for the coaches' statements. **While the people are still there**, open at `https://admin.hicoach.app` each student whose credit doesn't move, and each coach under "other hours in v1", and write them down. What to do with each: "Before the night", and "What the check's lines mean" |
| 9 | Only if the photos are copied: `bash rehearsal.sh live import files-dry`. Leave `files-write` for the night: line 10 wouldn't take the files out of the storage again | How many it would write |
| 10 | **Always, also when it stopped halfway:** `bash rehearsal.sh live import empty`, then `bash live.sh staff` | "v2 is empty." After line 7 it refuses once and names the cards: run it again with the number it gives |
| 11 | `bash rehearsal.sh live remove` | The copy, its key and Airwallex's list are gone. For the next time start at line 1, and put the list in again (`joshua-steps.md`, Q, step 5) |

After each line, paste to Claude what it printed and how long it took, and wait for the answer. Where to get the two scripts: "Have beside you on the night", above.

**On the rehearsal server instead**, the commands are the same without the word `live`, and `rehearsal.md` has each one. There is no line 1, and H has all four of
its steps. Afterwards `bash rehearsal.sh stop` turns its database machine off.

## The night, in order

A block that starts with `V1_DATABASE_URL`, `WRITE=1` or `bin/rails` is what runs inside, for Claude. **Joshua types the command in the table above,**
and `live.md`, "The night", has each one to paste.

1. **v1: stop new work, stop its scheduled jobs, let the last charges finish, run the coach payout once, then switch
   Sidekiq off** (the findings, section 5, steps 1 to 5). Delete nothing in Sidekiq and release no hold in Stripe yet: a
   no-go needs both (changed 23 Dec 2026).
2. **v1: take the final copy, then make v1's database read-only** (step 6). Switch off v1's Stripe
   webhook (step 7).

   **The copy starts with a new snapshot, taken after step 1.** Claude's login at Amazon copies the newest snapshot, a saved picture of the database. It can't make one of the
   old app, and the one Amazon makes by itself each night lacks everything since. Whoever runs v1 makes it (the names are from extracts of Amazon's help and others' pages, **not checked on the screen**):

   1. AWS console, region Singapore → **RDS → Databases** → the old app's database → **Actions → Take snapshot**.
   2. Name it `hicoach-night-` and the day, for example `hicoach-night-20270203`. Press **Take snapshot**, and write down the minute: **this is the minute the copy began.**
   3. Wait until it says **Available**, and only then make the database read-only.
   4. Joshua switches Claude's key on (`joshua-steps.md`, H, step 1) and gives Claude the name and the minute. Claude says which snapshot it copies, and when that one was made,
      before it starts.

   The rehearsal uses the snapshot of the night before, so this step is new on the night. Whoever runs v1 can try it before, at a quiet hour:
   it changes no data in the old app, but Amazon's help says that such a database can pause for some seconds up to a few minutes. Let them also look up at what hour
   Amazon makes its own nightly backup, and keep away from it: whether a snapshot can start meanwhile isn't checked.

   **Between the two, note four numbers from the old app's own admin pages. Only read, change nothing:** when the newest booking was
   made, when the newest message was sent, how many users there are, and how many bookings. `live import dry`, `write` and `check` print the same
   four from the copy, and **these four must be the same.** If they aren't, the copy was taken too early or lacks rows: "If a step stops halfway".
   - The commands give Singapore's time. A time that is exactly 8 hours earlier in the old app is the same time.
   - They give each count twice, without and with the deleted ones. The old app's must be one of the two.
   - **Not checked:** what the old app's pages show, as Claude never opened them. Look once before the night. If one of the four isn't there,
     whoever runs v1 gets it with this. It only reads:

     ```sql
     SELECT (SELECT max(created_at) + interval '8 hours' FROM bookings) AS newest_booking,
            (SELECT max(created_at) + interval '8 hours' FROM messages) AS newest_message,
            (SELECT count(*) FROM users) AS people, (SELECT count(*) FROM bookings) AS bookings;
     ```
3. **v2: job workers and the scheduler are off.** They stay off until step 9. Once the import's rows
   are saved, they would hold and charge cards, book weeks, pay coaches, lapse requests and tell people that their credit ends soon.
   The switch turns all of them off at once; `live.md`, "Every timed job", lists them. None has a switch of its own.
4. **Restore the copy and give it the read-only login** (`v1_reader`), as the rehearsal does
   (`docs/deploy/rehearsal.md`, "Loading a copy of v1"). The import refuses a login that can write. On the live server:
   `bash rehearsal.sh live load`. The commands of steps 6 to 8 have a live form too (`docs/deploy/live.md`, "The night").
5. **Close v2, then empty it.** hicoach.app is v2 and is open to everybody, so without this a moved person could sign in, book and pay
   there from the import on, before you have said go. In the admin panel open **Close HiCoach**, write why, tick "Nobody can sign in
   either", and type the emails of the people who help tonight (yours and the coach's, for step 7, and that of somebody whose moved account signs in with Google or Apple, for step 9) under "Let these people in".
   Leave "Hold and charge no card" unticked: the jobs are off, and step 9 needs them to hold cards. v2 stays closed when it is emptied.
   Now empty it. It holds the store reviewers' two sign-ins, and an earlier try's import if there was one. Empty it with
   `bash rehearsal.sh live import empty` (`docs/deploy/live.md`, "The night"), then put the staff list back. It runs
   `bin/rails v1:empty`, which refuses when the jobs are on, or a person or money is there that this night doesn't expect. What to do then: "If it is a
   no-go", step 3. It is the same on the way in: somebody can have joined in the days since hicoach.app moved.
   Not `db:drop`: the database refuses it while the web server is connected (tried 23 Dec 2026). No command
   removes only imported rows. A copy imported before 23 Dec 2026 (pull request #723) needs importing
   again too: it didn't write down which lessons came as booked, so a lesson within 48 hours of the import
   is cancelled there instead of going ahead. So does one imported before pull request #964 (24 Dec 2026): it didn't mark whose login a
   parent has to take over.
6. **A dry run, then the real run.** Read the dry run's report before the real one.

   ```bash
   V1_DATABASE_URL=postgres://... bin/rails v1:import
   ```

   ```bash
   V1_DATABASE_URL=postgres://... WRITE=1 bin/rails v1:import
   ```

   Its first line gives the time of the last booking or message in the copy. Compare it with when you stopped v1: a
   time hours or days earlier means an older copy was loaded. Load the right one (step 4) before the real run.

   Either stops, with nothing written, if a table's numbers do not add up or a moved student's credit
   differs from v1's.

   The note `a_parent_is_asked_for` counts the students under 18, by their birth date in v1, who have their own login. At the first
   sign-in the page asks for a parent, who takes the login over. That is not a fault, on the night or after it.
7. **Let moved credit pay for the lessons already booked, and book the moved weekly lessons 4 weeks ahead.** One command
   does both. A dry run, then the real run. "moved lessons booked on a card that moved credit now pays for" is how many
   lessons changed from the card to credit. The number after "and part of" is lessons where credit pays a part and the card the rest. "lessons made" is how many weeks it booked.

   ```bash
   bin/rails v1:fill_forward
   ```

   ```bash
   WRITE=1 bin/rails v1:fill_forward
   ```

   **Then the saved cards**, if Airwallex has sent its list back (`docs/deploy/joshua-steps.md`, Q). A dry run, then the
   real run, on a server with the live Airwallex keys: v2 asks Airwallex about each card first, and writes only those
   Airwallex says it may charge. About 60 cards should take less than a minute **(not measured: Airwallex can't be reached
   from Claude's machine)**. Read every "left out" line before the real one, and compare "cards in Airwallex's list" with the number of
   rows Airwallex says it sent: a list with whole rows missing looks right in every other way.

   ```bash
   V1_DATABASE_URL=postgres://... V1_CARDS_LIST=/path/list.csv bin/rails v1:cards
   ```

   ```bash
   V1_DATABASE_URL=postgres://... V1_CARDS_LIST=/path/list.csv WRITE=1 bin/rails v1:cards
   ```

   - `airwallex_not_asked`: Airwallex didn't answer about those cards. Run the same command again. Cards already written stay.
   - "Airwallex can't be asked about any card now": nothing was written. Run it again later, on another day if need be. It
     is no reason to stop the night: until then those people are asked for a card like anyone whose card didn't move.
   - "stopped and nothing was written": run it again once. If it says so again, tell Claude.

   The list stays in Google Cloud and never goes into the repository or a chat. The last lines give, by v2 login id, the
   people who have a lesson to come that needs a card and have none: HiCoach asks each of them once their lesson is within
   6 days, then each day, however long after the import that is. With no card by then, the lesson is cancelled 24 hours
   before it starts. The line above them starts "of those", for example "of those 60, in v2", with the ids of those without a card under it. The 60 are the
   people in v1 whose default card should move, not the rows of the list. Those of them "still without one" can also be people whose lessons their credit pays for, or who have none booked. A second
   list, for cards added after Stripe's export, is read the same way on any later day. After a no-go, `v1:empty` counts
   these cards among its rows of cards: they are
   safe to delete, because the same list gives them back at the next try.

   **Then one real card, your own, before the go.** With the jobs still off, sign in to v2 as a student whose card moved
   just now: yourself, if you had one in v1. While v2 is closed only the emails you let in (step 5) and staff can sign in. Ask a coach who is helping you for a lesson in 2 to 5 days that is paid by
   card. What you should see: v2 says "Booking sent" without asking for your card or for your bank's approval, and
   Airwallex's dashboard shows the lesson's price as held, not taken **(not checked: what the dashboard calls it)**. Then
   take the request back in v2 ("You took your request back. Nothing is charged."), and cancel the held payment in the
   dashboard: v2 lets a hold go by itself only once its jobs run, within a few minutes of them starting. A bank that says no here is a reason to stop and look before anyone else's card is tried.

8. **The numbers of the go or no-go check.**

   ```bash
   V1_DATABASE_URL=postgres://... bin/rails v1:check
   ```

   It writes nothing. First come the four numbers of step 2 again. Then ten lines that start `ok` or `NO`, and then the lines
   that start `note`. Where a coach can be named, the v2 coach ids to look at stand under the `NO` line. It
   ends "Every number passes." or "NO-GO". Then a person does the rest of the checklist in
   `docs/requirements.md` ("Go or no-go check"): an email login and a Google login both work, a
   sample of credit balances, a test card, a test payout.
   With the jobs off no email goes out. So a moved Google or Apple account can't finish its first sign-in (HiCoach emails it a code), and a
   forgotten password can't be changed. For the Google sign-in use a staff account, which needs no code, and try
   a moved one once the jobs are on, before the release.
   The test payout is real money, and can't be called back once it is sent. No coach has any in v2 on this night, so there is nothing
   to pay out. Try the payout in the days before the night, with the test lesson in `joshua-steps.md`, S, and not on it
   (Joshua, 24 Dec 2026, Q36).
   **Look at the notes "credit in v1 that didn't move" and the line "left out" under the bookings.** They count what a
   person had in v1 and won't see in v2. Nothing in v2 tells that person. Each of these people should have been written to
   already ("Before the night"). More than you wrote to? `bash rehearsal.sh live import credit` lists them. `expired_in_v1`
   needs nothing: v1 had ended that credit too.
   **Copy out the ids of the lessons staff look at:** those under way at the move that say "no card", those v1 never finished, and
   those whose payment can't be told ("What the check's lines mean", below). They can wait until the morning.
   **Look at the note "lessons with no card that are cancelled with nobody asked" before "Go".** It gives how
   many would be cancelled at the first run of the jobs and how many more in the day after the import. If that second number
   isn't 0, it ends with a time: the jobs must run well before it. A student whose saved card didn't move has none yet, and a lesson must have its card held 24 hours
   before it starts, or by the end of its free cancellation if that is earlier. The first run of the jobs
   cancels, free, every lesson already past that time, and its student was never asked for a card. A lesson
   that starts within 48 hours of the import is safe: it goes ahead, and its student is asked to
   pay at once. So with a free cancellation time of 24 hours, this note says 0 at the first run of the jobs if they start within a day. With 48
   hours it may not. For example: the import runs at 1 am on Monday, the jobs start at 5 am, and a lesson at 3 am on Wednesday is cancelled.
9. **Go, as soon as the check passes.** The photos (9b) come before this if there is time. Just before the "Go", whoever runs v1 takes
   the last look at the old app ("If something is wrong at a step", below): every time it shows must be before the minute the copy
   began. Then v1's Stripe holds for lessons still to come are written down and released
   (the findings, section 5, step 8), so nobody has the price held twice. v1's timed jobs stay where they are, switched off,
   until the morning after the release (step 9 there): without them the old app would open again
   and take no money for any card lesson already booked. Then start v2's jobs,
   soon after the import and well before the time in that
   note, so students have time to add a card. The person running the cutover turns v2's job workers and scheduler on, looks for 10 minutes ("Going back", below), opens v2 in the
   admin panel (**Close HiCoach**, "Open HiCoach"), and then v2 is released in the stores. Open it before the release: a store's
   reviewer can't sign in while it is closed. What the jobs do first is in "The first two days", below. If a store may still review the app, make the reviewers' two sign-ins again
   (`bash live.sh reviewers`; `docs/deploy/joshua-steps.md`, O, item 3), after the check above so its
   counts stay v1's. **No-go:** see "If it is a no-go", below.
9b. **Coaches' photos and videos**, once v1's files are copied (`docs/deploy/joshua-steps.md`, R). After step 8 and before
   the release if there is time. It can also be run on a later day, and again. `V1_FILES_DIR` is the folder with the copies.

   ```bash
   V1_DATABASE_URL=postgres://... V1_FILES_DIR=/path bin/rails v1:files
   ```

   ```bash
   V1_DATABASE_URL=postgres://... V1_FILES_DIR=/path WRITE=1 bin/rails v1:files
   ```

   The first is a dry run: it opens and checks every file and keeps none. Read its "left out" lines. `not_in_the_folder`
   means a file wasn't copied, `broken_file` that the copy isn't what v1 has.
9c. **The old app asks for the update. Waits for the answer to Q76** (`docs/decisions-to-check.md`, with the message to send). It is the plan's last step of the night
   (`docs/requirements.md`, "Cutover plan", 3). Without it the old app doesn't tell anybody to update, and its server is off. v2's own page **App versions** can't do it: it
   reaches only v2.
   - **Who:** whoever runs v1. The setting belongs to the old app, in Firebase Remote Config. Its name and its clicks go here once they have answered.
   - **When:** once both stores show 2.0.1 on a phone. Before that a store would still offer the old app.
   - **What you should see:** a phone that still has the old app says "Update required" when it is opened again. How long that takes: not known yet.
   - **To undo it:** the old value again. Write it on paper before the night.

10. **After a go: coach.hicoach.app sends students and parents to hicoach.app.** First open
    `https://hicoach.app/home` in a browser and see v2's sign-in page: until v2 answers there, a student
    would be sent to a page that doesn't exist. Then the clicks in `live.md`, "Step 10, coach.hicoach.app".

    - To check: sign in as a student at coach.hicoach.app and land on hicoach.app/home. Sign in as someone
      who is both a coach and a student and stay. To undo it, tell Claude: it is `STUDENTS_ON_WEBSITE=true` in the release
      workflow. The test site's workflow and `codemagic.yaml` stay without it.

Files (photos and videos) and saved cards are pieces 10 and 11 of the import plan. Files are step 9b. Cards need the list
Airwallex returns, which step 7 reads.

## If a step stops halfway

A closed Cloud Shell, a lost connection or a job that Google stops does no harm. **Wait 5 minutes and run the same command again.** Each
step writes all of its part or none of it, or goes on from where it was, so nothing is there twice. One person types the commands.

| The step that stopped | What is there | What to do |
|---|---|---|
| `live load` | The old copy, none, or half of the new one. The import can't read a half one | Run it again. The download addresses work for one hour: ask Claude for new ones if they have run out |
| `live import empty` | Everything, or empty tables | Run it again. If it refuses, read what it names again: somebody may have joined or paid meanwhile. Cancel or pay back that payment first ("If it is a no-go", step 3). Only then give the new numbers, or none when it says 0. If it still refuses, tell Claude: the backup made just before is the way back |
| `live import write` | Nothing, or all of it | Run it again. "v2 already holds an import from v1": it had finished. Go on to step 7 |
| `live import fill` | None of its lessons, or all | Run it again: it books nothing twice |
| `live import cards-write` | None of the cards, or all | Run it again: a card that is there stays |
| `live import files-write` | The files it got to | Run it again: it does the rest |
| `dry`, `fill-dry`, `cards-dry`, `files-dry`, `check` | Nothing was written | Run it again |

The steps that aren't a command:

| The step that stopped | What is there | What to do |
|---|---|---|
| 1. The old app's last charges or its payout | Some may be done, some not | Don't start the payout a second time before Stripe shows what went out **(what a second start does isn't checked)**. Going back is still possible |
| 2. The last copy | Nothing to use: the load refuses a copy that didn't end well | Take it again. The old app is stopped, so nothing is lost. Write down the new minute it began |
| 3 and 9. The jobs `off` or `on` | `api.hicoach.app/up/jobs` says which | Press again (`releases.md`) |
| 9. Releasing the old app's holds | Some released, some not | Tick each one on your list as it goes, and go on from the first without a tick. If you turn back, only the ticked lessons are charged by hand |
| 9. The release in the stores | One store may have it and the other not | That is past the point of no return: go on. Whoever has no new app yet uses hicoach.app in a browser |

**Why it stopped.** What the command prints tells you:

| It says | What happened | What to do |
|---|---|---|
| "A step is still running at Google" | A window closed before its step ended, or somebody else started one | Wait 5 minutes and run it again |
| `ConnectionNotEstablished`, `ConnectionFailed` or `NoDatabaseError` | The database couldn't be reached. Nothing of this step was written, unless it broke in its very last moment | Wait 5 minutes and run it again. The third time: tell Claude |
| `DiskFull`, "No space left" or "could not write init file" | The database's disk is full. Google adds space by itself, so it shouldn't happen | Tell Claude, then run it again |
| "Airwallex can't be asked about any card now" | Airwallex doesn't answer. It gives up after three cards in a row, about 2 minutes. No card was written | Go on with the night without the cards. Run `cards-write` later, also on another day |
| "left out, airwallex_not_asked: 6" | Airwallex didn't answer about those 6. The others are written | Run `cards-write` again: it does the rest |
| "relation ... does not exist" or "permission denied" about `bookings` | There is no whole copy of the old app: the last load didn't finish | `live load` again, then the same command |
| One of the four numbers isn't what you noted in the old app (step 2), or far fewer "in v1" than at the last rehearsal | **The wrong copy, one taken too early, or one with rows missing.** "Every number passes." doesn't rule it out: that compares v2 with the copy | Before `write`: `live load` with the right copy, then `dry` again. After `write`: `live load`, `live import empty`, and everything from step 6 again |
| "The backup didn't work, so nothing was emptied" | Google made no backup | Run `empty` again. The second time: tell Claude |
| "The pictures of coaches' IDs couldn't be deleted" | Google's storage didn't answer, or hasn't passed on the right to delete them yet, so nothing was emptied: pictures from tests must not stay behind | Wait a minute or two and run `empty` again. The second time: tell Claude |
| Nothing at all, and "The step ended with an error" | The job was stopped, or its lines aren't there yet | Wait 5 minutes and run it again |

Tried on 23 Dec 2026 on Claude's machine, on made-up data of the real size: each writing step was killed at several moments and run again,
and started twice at the same time; the database was switched off before and during a step; its disk was full; Airwallex (a stand-in)
answered nothing, or not about every card; the copy was empty, half full, closed to the import, or replaced while it was read; and `empty` ran
beside `write` and `fill`. Nothing was ever half there. In the end v2 held the same rows as after a night with no stop. **One fault was
found and repaired:** an `empty` that stopped in the middle could leave v2 without one table, and running it again then failed each time.
Not tried: Google Cloud's own part, and the steps that aren't a command.

## If something is wrong at a step

**Before step 1**, on a phone with Wi-Fi off, open `https://hicoach.app/home`, `https://api.hicoach.app/up` and `https://admin.hicoach.app`. These
addresses and their certificate are set up days before the night (`live.md`), and nothing in steps 1 to 9 changes them. If one doesn't open, or
the phone warns about the certificate, **don't begin**: the old app is still open, and another night costs nothing.

**The last look at the old app, just before "Go".** The check compares v2 with the copy, never with the old app itself. So a booking that the
old app took after the copy is missing in v2, and the check still says "Every number passes." (tried). Whoever runs v1 runs this on the
old app's own database. It only reads, and the times are Singapore's:

```sql
SELECT 'bookings' AS what, max(updated_at) + interval '8 hours' AS last_change FROM bookings
UNION ALL SELECT 'payments', max(updated_at) + interval '8 hours' FROM payment_transactions
UNION ALL SELECT 'credit', max(updated_at) + interval '8 hours' FROM wallets
UNION ALL SELECT 'cards', max(updated_at) + interval '8 hours' FROM payment_methods
UNION ALL SELECT 'weekly lessons', max(updated_at) + interval '8 hours' FROM recurring_lessons
UNION ALL SELECT 'messages', max(created_at) + interval '8 hours' FROM messages;
```

Every time must be before the minute the copy began. **(Tried on the made-up copy, not on v1.)**

| What is wrong | How you see it | On or back | Going back loses nothing until |
|---|---|---|---|
| The old app won't stop, or its last charge or payout fails | Step 1 | Back: open it again. Nothing has moved | Any time. A payout already sent stays sent, as on any Sunday |
| The copy fails, or is an old one | `live load` says STOPPED, or the first line of `live import dry` gives a time hours too early | On: take or load it again. Back if "Loaded." isn't there by 2:30 am | The old app's holds are released (step 9) |
| **The old app took a booking after the copy** | The last look, above: a time later than the copy | Before "Go", on: first find how it got in and close that. Then a new copy, `live load`, `live import empty` and everything after it again. After 2 am there is no time for that: back. `live import check` doesn't show a late cancellation even with the new copy loaded, so don't go by it | The old app's holds are released |
| The same, seen only after "Go" | A student or coach says a lesson is missing | On. Write down who and when, and the coach books it in v2. A package bought that late was paid in Stripe: send Claude the name and the hours | Too late to go back for one booking |
| The import stops: "stopped and nothing was written" | Step 6. The dry run says it first | Send Claude the lines. Back if the check hasn't passed by 3:10 am | The old app's holds are released |
| **The jobs are on too early, before the import** | `live import empty` and `write` refuse: "The jobs are on" | On: switch them `off`, wait 5 minutes, run it again. Nobody was in v2 to hear anything | The old app's holds are released |
| **The jobs are on too early, after the import** | `live import fill` and `check` refuse with the same words. `cards-write` doesn't | On: switch them `off` at once, then `fill`, `cards-write` and `check`. An hour of it, tried: 1 person was asked for a card that came over in the next step, and every number passed. Tell those people they need do nothing. A lesson about 24 hours away can be cancelled in that hour for want of the card (not tried): tell Claude how long the jobs were on, so that it looks. With the cards already in, prices are held too: release the old app's holds for those lessons, or they are held twice | The first email. After it, "Going back", the row "jobs on, not released" |
| `hicoach.app` or `api.hicoach.app` stops opening during the night | A phone with Wi-Fi off. Try a second phone first | The commands of steps 4 to 8 go on: they don't use these addresses. **No "Go" until all three open.** Not by 3:30 am: back | The old app's holds are released |
| A command stops, or Cloud Shell closes | "If a step stops halfway", above | On: run it again | The old app's holds are released |
| **Close HiCoach** isn't in the admin panel | Step 5 | Don't empty. Only staff who may approve payouts can use it: sign in with that account. Still not there: send Claude what the page shows. Back if "v2 is empty." isn't there by 2:40 am | The old app's holds are released |
| **The bank says no to the one real card**, or v2 asks for the card again | Step 7 | First find out if it is only this card: save it again in v2 by hand and send the request once more. If that works, the moved cards are at fault: tell Claude, and no "Go" before you both know why. Not by 3:30 am: back. If that fails too, try another person's card. If no card can be held at all: back, because nobody could pay | The old app's holds are released |
| **A check by hand fails** | Step 8 | Back if nobody can sign in with an email and password, if no staff account can sign in with Google, or if a credit balance differs from the old app's and Claude can't say why by 3:30 am. If it is one person's sign-in and others get in: write the name down and go on | The old app's holds are released |
| A hold in the old app can't be released | Step 9 | On. Write it down and go on with the next. The student sees the price held twice until the bank lets the old one go, in about a week **(not checked)**. The old app is off, so it takes nothing. Try that one again in the morning | |
| The coach who helps, or the person with a moved Google or Apple account, doesn't answer | Steps 7 and 9 | The coach needn't be awake: nobody has to answer the request, and you take it back. Tell them the day before. For the Google or Apple account have two people's numbers. If neither answers, Joshua decides. Recommended: go on, and ask somebody in the morning | |
| v2's jobs don't start | Step 9: `api.hicoach.app/up/jobs` still says "not running" | Press again (`releases.md`). Back if they aren't running by the last hour in "The hours of the night" | A few lessons in the next 24 hours have no hold in the old app: charge those by hand |

"Back" is always "If it is a no-go", below. Until the old app's holds are released, the only thing in v2 that needs looking after is somebody who
joined, booked or paid on hicoach.app meanwhile, and `live import empty` names those who paid or joined.

**Tried on 23 Dec 2026 on Claude's machine**, on made-up data: the late booking, the late cancellation, and the jobs on before and after the import. The
rest is read from the commands and this page. A slow address, a missing certificate and everything about v1 weren't tried.

## If it is a no-go

Nothing is lost as long as v2's jobs were never switched on: v2 has then emailed nobody and charged nobody, except the one
real card you tried yourself. In this order:

1. **v2's jobs stay off, v2 stays closed**, and it isn't released.
2. **The one real card:** take the request back in v2, and cancel the held payment in Airwallex's dashboard (step 7).
3. **Empty v2 now, before the old app opens.** Closed, nobody but the people you let in could book or pay there. If it wasn't
   closed the whole night, somebody may have. Run `bash rehearsal.sh live import empty`. It refuses, deletes nothing, and says up to three things:

   - **People who joined v2 themselves**, each with a page in the admin panel. A stranger doesn't stop the no-go. Open each page and
     write down the name and the email: emptying deletes their account. They are written to in step 6.
   - **Money at Airwallex that HiCoach would forget**, each with its id, the amount, where it stands and the page of who paid.
     Write down the name and the email. Then open each id in Airwallex's dashboard. Cancel what is held or still waits
     for the student: left open, they could still finish paying. Return only what Airwallex
     shows as still taken and not disputed: part of it may be back already. A payout sent to a coach can't be called back: write it
     down. Returning money by hand is right on this night alone, because emptied, HiCoach can't do it any more.
   - **Rows of real money or cards.** After a night with moved cards that is mostly those cards.

   Send Claude what it said, and what you did with each payment. Then run it again with all three, for example
   `bash rehearsal.sh live import empty rows=42 people=1 settled=int_a,int_b`. Leave out what it didn't name. `settled=` takes the
   ids of payments you have dealt with, never one you haven't: it is the only thing that lets one through.
   **If it refuses again, read the names again.** Somebody you let in, or somebody before you closed v2, joined or paid meanwhile: deal with that one first, then add it.
4. **The old app opens again.** Its Stripe webhook on, its database writable, Sidekiq on, its scheduled jobs on, its API
   open (the findings, section 5). Because step 1 deleted nothing, every hold and charge it had planned is still there.
   **(Not tried: Claude can't see or run v1.)**
5. **Look at one card lesson** within the next day in v1: it still has its hold in Stripe, or its hold job in Sidekiq. Not so for a
   lesson whose hold was released in step 9 of the night: it has neither, and is charged by hand from the list you wrote.
6. **Write to whoever you wrote down in step 3.** Who joined: the account is gone, and they can join again later. Who booked or paid:
   the lesson or package isn't there, and their money is on its way back. Claude drafts it, you send it.
   HiCoach can't name who booked without paying, or with credit, nor their coaches. So the message to everybody says: "Anything you
   booked or changed on hicoach.app that night is gone. Please book it again."
   **Then tell coaches, students and parents the new date** (`announcement.md`, "Who sends it").
7. **Before the next try**, run `live import empty` again (step 3: what it names, you deal with first), and take a new copy of v1: the old one is out of date once v1 opens.

**Walked on 23 Dec 2026 on Claude's machine**, on made-up data: the night up to the check, then stopped. The copy of v1 still held
every login, booking, credit balance and card it had before. `empty` refused, counted the 41 cards, and emptied v2 when it was
given that number. The import, the cards and the check then ran again from the start, and every number passed.

## Going back

**Joshua decides, nobody else.** The last hour is **4 am** (Q30), with the jobs running by then. Each step before it has an earlier
hour: "The hours of the night". The old
draft announcement says that HiCoach is off until 5 am, and how long it takes to open the old one again has never been measured.

| You are at | Can you go back? | What can't be taken back | How |
|---|---|---|---|
| Steps 1 to 4: v1 stopped, copy taken and loaded | Yes | Nothing | v1 opens again. v2 has nobody in it |
| Steps 5 to 8: v2 filled and checked, jobs off | Yes | Nothing, if v2 was closed: no email, no charge | "If it is a no-go" |
| Step 9, the old app's holds released, v2's jobs still off | Yes | A few lessons in the next 24 hours have no hold in v1 | "If it is a no-go". Then charge those lessons by hand in Stripe, from the list you wrote |
| Step 9, v2's jobs on, not released | Yes, and sooner is better | The emails that went out, the prices held on moved cards, and later the lessons v2 cancelled | Jobs `off`, wait 5 minutes, then "If it is a no-go". Before emptying, open the people step 7 listed as having no card (Admin, Students) and write down their names: they are the ones who got an email. Write to them. **A lesson v2 has already charged:** emptying names it. Pay it back in Airwallex before the old app opens or anyone charges it in Stripe, or the student pays twice |
| Step 9, "HiCoach is open.", not released | Yes, but people can book and pay on hicoach.app from that minute. So press release straight after opening | All of the row above, and whatever people booked or paid meanwhile | **Close HiCoach** first, with "Nobody can sign in either". Then the row above. Emptying names each payment and each person who joined, but not who booked with credit or without paying ("If it is a no-go", step 6) |
| Step 9, released in the stores | **No** (decided 7 Dec 2026) | Bookings and payments exist only in v2 | "When v2 is open and something serious is wrong" |

What had gone out on the made-up data, with the jobs on at 1:45 am:

| After | Emails | Held on cards | Lessons v2 had cancelled |
|---|---|---|---|
| 5 minutes, and still the same at 5 am | 6, to 6 people | S$190, 2 people | 0 |
| 9 am | 8, to 6 people | S$334.50, 3 people | 2 |

So wait 10 minutes after "Jobs are running.", look at the admin panel and Airwallex's dashboard, and only then open and release. It looks right when:

- each price held in Airwallex is the price of a lesson in the next 6 days that a moved card pays for, less any part that credit pays, and no lesson is held twice in it.
  A card its bank says no to, or wants to approve, has no held price: Airwallex shows the try. A few are normal. The lesson stays, and HiCoach asks for another card.
  Only one that starts later than 48 hours after the import, or that step 7 booked, and whose free cancellation is already over or that starts within 24 hours, is cancelled, free. A lesson booked in the
  old app for those 48 hours is never cancelled for its card: if one is, don't open. If most cards are refused, don't open.
  If Airwallex shows no held price and no try at all, though moved cards pay for lessons in the next 6 days, don't open;
- no more lessons are cancelled than the first number in the check's last note, beyond those of refused cards;
- no more people got "Add your card" than the check's note counts as having no card, beyond those of refused cards. At night it can be none: most wait until 8 am.

Anything else: don't open. Switch the jobs `off` and send Claude what you see. If you and Claude don't know by 4:30 am what it is and that it is safe, go back: the row
"v2's jobs on, not released" above. Don't go to sleep in between: neither app holds or charges anything then.

**Tried on 23 Dec 2026 on Claude's machine**, v2's side only: the jobs ran for an hour, were switched off, v2 was emptied with the number it
named, and the night ran again from the import. Every number passed. Opening the old app again was never tried.

## When v2 is open and something serious is wrong

Twenty people have booked and paid, and then a fault shows. The old app is no way out: it knows none of those lessons or payments.

1. **Close HiCoach** (admin panel). At once nobody can book, buy, save a card or make an account, in the app or on hicoach.app. They read
   "HiCoach is closed for a short while", and still see, move and cancel what is booked, and save a card for it when it needs one. Leave "Nobody can sign in either" unticked, or
   people can't get in to cancel. Tick "Hold and charge no card" only when the amounts are wrong. Otherwise leave holds and charges going: a
   lesson with no hold is not safely paid, and one whose card then says no within a day of it is cancelled. A package payment already under way is still taken. hicoach.app says on every page
   that it is closed. The app says it only when somebody presses a button: put a line on top of it too (**App versions**).
2. **HiCoach charges a wrong amount, cancels lessons or sends wrong messages: switch the jobs `off`.** The clicks are the first thing in
   `bad-days.md`. It takes some minutes **(not measured)**. It stops charges when lessons end, holds for lessons already booked, payouts, cancellations by the clock,
   emails and pushes. Tell Claude what you saw.
3. **Approve no payout** until the fault is understood. Money that has reached a coach's bank is hard to get back.
4. **When the fix is out, switch the jobs `on`, then open HiCoach.** Both catch up by themselves.
5. **Never put back an older copy of the database.** It loses the bookings and not the payments. A copy may be made beside the live one, to read from.
   If the data is gone, or wrong nearly everywhere: `bad-days.md`, "The data is gone or wrong", with Claude.
6. The rest, and what never to do by hand in Airwallex: `bad-days.md`.

**Tried on 23 Dec 2026 on Claude's machine**, with a stand-in for Airwallex. The jobs came on at 1:45 am, and between 10 am and 3 pm 20 moved
people used a card: 8 bought a package (S$5,870) and 12 booked a lesson (S$896.54). At 6 pm the fault showed.

| What was done | Four days later |
|---|---|
| Nothing | 12 lessons taught and charged, every package there |
| Jobs off from 6 pm to 6 am, then on | The same: the same lessons, charges, earnings, credit and number of emails |
| HiCoach closed from 6 pm to 6 am with no card held or charged, then opened | The same: the same lessons, charges, earnings and credit |
| An older copy put back, from 10 am | The 8 packages and the 12 lessons are gone. Airwallex has taken S$5,870 and holds S$896.54 that HiCoach knows nothing about. **Nothing in HiCoach says so: no error, no alert** |

**The jobs off for longer**, tried the same day in the same way: from 6 am on a Saturday, with lessons and classes to charge, requests, a renewal,
a payout and a card that began to say no.

| Off for | A week later |
|---|---|
| 13 hours, 24 hours | The same charges, earnings and money owed as with no stop. All of it came late, a few minutes after the jobs were on |
| 72 hours | Different, for the four reasons below. Still nothing taken twice, and Airwallex had taken exactly what HiCoach recorded |

1. **A hold runs out.** The stand-in let each go after 7 days, as most cards do. So for six lessons and two classes nothing was held any more, and
   the card was asked afresh. Two said no: S$140 is owed, and those two coaches wait for it.
2. **A lesson with no card isn't cancelled a day before.** In that week it was taught, and HiCoach said nothing was owed. This needs only 24 hours
   off. Since #1303 (M163) the student owes it and is told, and the coach is paid once they pay. Both may have stayed at home: ask the coach.
3. **A class with too few students isn't cancelled** when the jobs were off from 8 pm the evening before until it started. In that week the one
   student in it was charged. Since #1303 (M164) nobody pays until staff mark on the **Unpaid** page whether the class was held: ask the coach.
4. **Whoever asks for a code by email gets none** while the jobs are off, so they can't set a new password. They ask again when the jobs are back.

**How long the jobs may be off at most: 20 hours, and never from 8 pm until the first class of the next day starts.** Longer than that, something
can go wrong that doesn't put itself right:

| The jobs were off | What HiCoach can't put right by itself |
|---|---|
| From 8 pm the evening before until a class starts: 11 hours for a class at 7 am | 3, above |
| From 24 hours before a lesson until it starts | 2, above |
| For about 23 hours from the end of a lesson | 1, above. The money is held 6 days before the lesson, and most cards let go after 7 |

Back on even a minute before the class or the lesson starts, HiCoach still cancels it, free (tried). The 23 hours are worked out, not tried. Every shorter stop
puts itself right. On the night of the move, the jobs must be on by the last hour
in "The hours of the night".

If it was longer, write to everybody with a lesson in that time, and afterwards send Claude the dates: it lists the lessons under 2 and 3.

Not tried: any of this on Google Cloud.

## The morning after

The emptying took away everything that was typed into the live server before the night. Put it in again, in the admin panel:

1. **Staff**: every colleague, and who may approve payouts. `bash live.sh staff` put back only the person you typed.
2. The banners and promo codes you had made. **The fee** is the first one again, 3.6% and S$1 for each payment: look at **Fee**. Another one can only start 14 days later
   (`joshua-steps.md`, M).
3. The coach who helped, and the coach the reviewers saw in Find a coach: each makes their page again.
4. The alerts, the keys, the word list and the settings in GitHub stay. The emptying doesn't touch them.

**Then what the check left for this morning.** Claude has the lines the check printed:

5. The three lists for staff, and the lessons of the old app that were never paid: "What the check's lines mean", below, says what to do with each.
6. Write to the coaches whose weekly lessons still wait for their answer: they have a week from the move ("The first rehearsal", below).
7. Whoever runs v1 deletes the old app's timed jobs, once v2 is out in both stores (the last row of "The night on one page").
8. If the message that HiCoach is open has gone out: back to one server, the second line in `live.md`, "When a crowd comes: the opening". Forgotten, it costs about US$26 a month.

## The first two days

What the jobs do on the moved data once they are on. Walked on 23 Dec 2026 on Claude's machine: every timed job in
`backend/config/recurring.yml` at its own minute for 48 hours, on a made-up v1 with 21 bookings to come, moved in the night
of Sunday to Monday, with the jobs on at 1:30 am. Airwallex was a stand-in and nobody added a card. No job failed. Moved credit
already paid for card lessons (pull request #904). Without that, more people are asked for a card. The real v1 had 4 bookings to come on 17 Dec, so expect fewer.

| When | What | How many on the made-up data |
|---|---|---|
| 8 am. Within 5 minutes of the jobs starting for somebody who needs the card by 8 am, or whose lesson of the first day starts by then | "Add your card" by email and in the app, to people with a lesson in the next 6 days or so that needs a card, and none saved | 6 people |
| Within 5 minutes of the jobs starting, at any hour | The price of each lesson in the next 6 days held on a moved card. Held, not taken | 4 lessons, 3 people, S$283 |
| At each lesson's deadline, 24 hours before it starts | A lesson with no card by then is cancelled, free. The student gets an email, the coach a notice in the app | 2 lessons: one at 8 am the first morning, one the next afternoon |
| When a lesson ends | The held price is taken, or the credit used | 3 cards charged, S$210. 2 lessons on credit |
| When a lesson that started within 48 hours of the move ends without a card | "Your lesson on Fri 1 Jan isn't paid for yet", with the lesson's own day. The student can't book until it is | 1 person, S$74 |
| 10 am the next day | "Add your card" again, once a day, to whoever still needs one | 4 people |
| 3:17 am | Weekly lessons get their next week | 1 lesson |

This walk was before lessons in the second 24 hours were kept too (M116). The first of the 2 cancelled lessons now goes ahead,
and is owed if nobody adds a card.

Nobody else hears anything: 13 emails to 6 people in two days, out of 771 logins. Nobody gets a push until they have
opened the new app. No coach is paid until they add a bank account.

- **Some have about a day to add a card.** A lesson in the first 48 hours goes ahead without one. A lesson early on the third day
  needs one 24 hours before it. With the jobs on at 1:30 am, its student is told at 8:00 am, so there is less than a day left. An
  "Add your card" goes out at night only when 8:00 am is too late for it. The check's note says how many lessons need a card within a
  day of the import, and by when the first one does. Ring or message those students and their coaches yourself before the go.

## The first 24 hours: what staff see

Walked on 23 Dec 2026 on Claude's machine, on made-up data and with a stand-in for Airwallex.

| What happens | What staff see | What to do |
|---|---|---|
| Cards are held and lessons charged as they should | Nothing | Nothing |
| A moved student has no card | Nothing at first. After a lesson is taught unpaid: **Unpaid** in the admin panel | Open Unpaid once a day. HiCoach has emailed the student once, and they can't book until it is paid |
| **Airwallex refuses a card that moved** | An email, "Error report:", at the first try, with the lesson and a link to the student **(from pull request #1364 on; before it, only a line in the log)** | Ask the student to add their card again, the same day: the lesson is cancelled 24 hours before it starts |
| Somebody can't sign in | They write to you. The panel doesn't show failed tries | `staff-handbook.md`, section 9 |
| The jobs' server stops in the middle of a job | Nothing | Nothing. A hold was found again in 2 minutes and not made twice. An email came once, 9 minutes late |
| The jobs stay stopped | The `/up/jobs` alert by email | `bad-days.md` |

Not tried: what Airwallex really answers for a refused card, and a real Google or Apple sign-in.

**Since that walk (24 Dec 2026) staff hear more, by email.** Not walked again; the 9:43 am line was tried in a test, the others were read in the code:

| When | What comes | What to do |
|---|---|---|
| 8:39 am, only when something waits | "HiCoach: work is waiting": how many disputes, disagreements, failed refunds, payouts, IDs to check and cases on Unpaid | Open each link |
| 9:43 am, on the first three mornings | "Airwallex and HiCoach differ" names your own test payments, refunds and payouts of the night and the two days before it: emptying v2 made HiCoach forget them | Compare it with the list of your tests. Anything that isn't on it goes to Claude |
| From 10 am on the first day | Nothing to staff. People whose moved credit ends within 14 days get their notice, and one email if the notice didn't reach a phone | Nothing |

The one of 8:39 am goes to hello@hicoach.app, or to the address in `REPORTS_EMAIL` (`live.md`, "Every setting and key"). The one of 9:43 am comes as "HiCoach: something failed", to the people named for the alerts (`live.md`, "Watching it"). Somebody has to read both from the first morning.

## The first eight days

The same walk, from 1:45 am on Tue 29 Dec 2026 to 9 am on Wed 6 Jan 2027, over New Year and one Sunday. Every timed job ran at its
own minute, twice: once with nobody doing anything, and once with people adding a card, cancelling, answering requests and
closing an account. A larger made-up v1: 23 bookings to come and 24 credit balances, with odd rows of every kind. Airwallex was a stand-in.

| | Nobody does anything | People act |
|---|---|---|
| Lessons before the move charged | 0 | 0 |
| Notices about a lesson before the move | 0 | 0 |
| Lessons charged to a card | 3 | 7 |
| Lessons cancelled because nobody added a card | 8 | 7 |
| Lessons still owed for (they started within 24 hours of the move; it is 48 now) | 2 | 1 |
| Moved credit lost | 0 minutes of 5,153 | 0 minutes of 5,153 |
| Emails | 30, to 6 people | 38, to 8 people |

- **Most of the first week's trouble is cards.** The person with most card lessons and no card got 11 emails in 8 days, and lost
  3 lessons. A message from their coach in the first two days helps more than an eleventh email.
- **A request a student made in v1 and the coach never answered lapses at its usual time**, also in the first night: one for
  6 am lapsed at 5 am, and the student was told. The two weekly requests v1 never answered get a week ("The first rehearsal", below).
- **Coaches earn nothing in v2 for a lesson on moved credit.** v1 paid them when the hours were bought. Some may ask.
- **No payout goes out by itself.** A coach adds a bank account and asks for it, and staff approve it.
- **Every coach's ID is checked before their first payout** (Joshua, 26 Dec 2026, D132), also for a coach the old app called verified:
  nothing shows that anybody saw their ID. Coaches do nothing before the night. The app asks them for a picture of the front and
  the back of it, and nobody calls. Staff open **Payouts**, "IDs to check", and check each one with ICA, or a work pass with MOM
  (`docs/staff-handbook.md`, section 11). Look every day in the first week, and finish before the first Sunday: a payout whose ID isn't
  checked waits, and goes with the next approval after it. After "Ask again" the coach gets a notice. Write
  yourself to a coach whose payout says "No picture yet", and to one who can't sign in.
- **Somebody with moved credit left can't close their account.** HiCoach says how many hours and with whom.

- **Every coach is asked for a WhatsApp number at their first sign-in**, also one who was a student in the old app. It is
  the first screen, it says who sees the number, and they can't go on without it. They are asked once. That is not a fault:
  v1's number for a coach doesn't move, so that coaches read who sees it first (Joshua, 24 Dec 2026, P33).

## The first month

The same walk went on to 8 Feb 2027, with three coaches asking for payouts, three students buying packages and staff approving on
Sundays. Each amount was worked out by hand before the run, and every one came out the same to the cent. Airwallex was a
stand-in. The jobs that run every few minutes ran in 9 minutes of each hour, the hourly and daily ones at their own minute.

| What happened | By hand and in the run |
|---|---|
| Sun 3 Jan, the first payout: two new S$99.99 lessons on 29 and 30 Dec, and nothing for a lesson on moved credit | S$190.78 |
| Sun 10 Jan: one S$90 lesson on Fri 1 Jan (S$85.76) and a S$810 package paid upfront (S$775.34) | S$861.10 |
| Four lessons on moved credit, 31 Dec to 21 Jan | S$0 for the coach |
| A S$340 package for 4 hours, bought by a student with moved credit: the moved credit is used first, then the package. It renews when its last hour is booked, Fri 22 Jan | charged S$340 on buying and S$340 on renewing, once |
| The first lesson from that package, 28 Jan | S$81.31, paid Sun 31 Jan |
| 3 unused hours of a new S$300 package end on 30 Jan | S$215.03 for the coach, paid Sun 7 Feb |
| Moved credit that ended unused: 10 balances | S$0 for the coach, nothing charged |

- **A lesson on Friday can't be paid out that Sunday.** Its money is ready 48 hours after it ends, and a coach asks by Saturday
  11:59 pm. For a lesson on Fri 1 Jan the first Sunday is 10 Jan. Some coaches will ask why.
- **Credit that is about to end.** In this run 10 of the 24 moved balances ended by 7 Feb, some within days, and the students heard
  nothing. Since #1130 each is told once, 14 days before, or on the first day when less is left: a notice in HiCoach and a push. Since #1894 whoever the notice
  didn't reach on a phone gets one email too, unless they stopped such emails. In the first week, still open Students in the admin panel, pick "With unused credit", look for dates
  in the next month and write to those people. Staff can give one more time from the student's page, but only before it ends.
- **A weekly lesson stops after three weeks without a card.** The student and the coach are told each time.

## What the check's lines mean

The lines come in this order.

| Line | Fails when |
|---|---|
| "v1's people" | somebody in v1 is neither in v2 nor left out with a reason |
| "v1's lessons, past ones too" | the same for a booking |
| "v1's bookings for the next 4 weeks" | a booking v1 holds is not a lesson in v2 with the same coach and start, and the import recorded no reason for leaving it out |
| "weeks of moved weekly lessons in the next 4 weeks" | a week of the next 4 has neither a lesson nor a skipped week: the fill forward has not run |
| "moved weekly lessons with two lessons on one date" | a moved weekly lesson has two lessons on one Singapore date |
| "weeks attached to moved weekly lessons" | a lesson is tied to a week its weekly lesson does not have |
| "moved credit" | a moved balance has more reserved or used than it holds |
| "coaches' experience texts" and "packages' bullet points", a line each | a text is neither in the coach's bio in v2 nor left out with a reason |
| "bookings v1 still owes a refund on" | any are left: settle them in v1 first |

The line "left out" under v1's bookings gives the reason for each one left out.

**The `note` lines fail nothing.** They come in this order:

1. "left out for a person to settle", a line for each reason ("Before the night", items 2 to 4).
2. "weekly lessons not moved", a line for each reason ("Before the night", item 6; `coach_has_no_rate`: item 8). `deleted_in_v1` and `not_running_in_v1` need nothing: v1 had stopped them. Any other: send Claude the line.
3. "dates to come on which a coach had other hours in v1": below.
4. "credit in v1 that didn't move", a line for each reason (step 8).
5. People and coaches "moved without a name" ("Before the night", item 7).
6. "taken in v1 for lessons that didn't move", "credit below zero in v1", "WhatsApp numbers", "pairs of lessons" and "card lessons to come with no price": the five notes below.
7. "lessons under way at the move", "moved lessons whose payment in v1 can't be told" and "finished lessons that weren't paid in v1": below.
8. "people with a lesson to come that needs a card, and no card", then "lessons with no card that are cancelled with nobody asked" (step 8).

Five more notes, best read on the rehearsal's check, a week before the night:

- **"taken in v1 for lessons that didn't move":** v1 took this credit or card money for a lesson it hasn't finished, and the
  lesson isn't in v2. No other note says how much. "Before the night" says what to do for each reason. One settled in v1 is
  gone from the next check. `bash rehearsal.sh import credit` lists them by id, under the balances.
- **"credit below zero in v1":** those students start with no credit in v2. What they owe in lessons isn't carried over.
- **"WhatsApp numbers that look like a Singapore mobile behind another country's code":** for example +44 and 9123 4567. The
  import keeps the number as v1 has it. Ask the person, who corrects it in the app.
- **"pairs of lessons to come at the same time with one coach":** both lessons moved. Ask the coach which one stays.
- **"card lessons to come with no price in v1":** each one moves as free: nobody is charged and the coach earns nothing. If one was
  meant to be paid, the coach and the student agree on it before the lesson: cancel it, which costs nothing, and book it again at the coach's price.

**Three lists for staff** (Joshua, 24 Dec 2026, M114 and M115). Each gives ids and prices, no names. A v2 lesson id
goes in the admin panel's address, `/admin/lessons/` and then the id. Copy the lists out of the check on the night, before "Go".

- **"lessons under way at the move":** each one says who pays. "paid in the old app", "credit pays", "the card that moved pays" and
  "nothing to pay" need nothing. **"no card: the student owes it after the lesson"** means HiCoach asks the student to pay once it is over. They can't book until
  they have, and the coach is paid once the money is in. If they pay another way, mark it on **Unpaid** in the admin panel ("Paid to HiCoach" or "Paid the coach
  directly"), or HiCoach asks them again. With the move at night there may be none.
- **"left out for a person to settle, still_open_after_its_end":** gives v1's booking ids, because these lessons aren't in v2. One that ended between the old app's
  last minute and the import is here, and so is a request the coach never answered. HiCoach charges nobody for these. Look in v1's record whether the lesson was
  taught and charged. If it was taught and not charged, agree with both how it is paid.
- **"moved lessons whose payment in v1 can't be told":** for example one the old app refunded. For 2 weeks after the lesson its coach can still
  give credit back for it in v2, also when the student already has the money back. The ids are the ones where that is still possible. Look each one up
  in v1's record and in Stripe. If the student already got the money, tell the coach not to give credit for it.

**"finished lessons that weren't paid in v1"** (Q90): how many, what they come to by v1's prices, for how many a payment
failed, and for how many v1 has no payment at all (they may have paid another way). HiCoach asks nobody for this money and
stops nobody from booking. The line under it gives the page of the admin panel with the student, the coach, the day and the amount of each: the names
are there and not in the check, because Google keeps what the check prints. They can wait until the morning. Settle each as you do in the old app. A lesson stays
on the page after that, because HiCoach can't see it. Ids listed with "no price in v1" are on the page too, at the coach's price, and need nothing.

**"dates to come on which a coach had other hours in v1":** the import moves these hours, so only the few it couldn't tell for sure are
listed (no hours given, past midnight, or no date). v2 offers the coach's usual hours on them. If the number is 0, there is nothing to do. In the
rehearsal on the live server, before its line 10 empties it, open each coach at `https://admin.hicoach.app`: Coaches, any coach, then put the id in the address in
place of the one that is there. Write to them a week before the night. After the move they block hours with a busy event in the calendar they connected, or the
whole day with "Set a holiday" in Schedule, which cancels that day's lessons. Extra hours on one date can't be opened: a student
can ask for a custom time, or the coach sends a lesson link.

## How long each step took

**For Joshua: with no fault, HiCoach is closed for about 3 hours that night.** From a stop at 1 am it opens at about 4:05 am. The longest step is waiting up to an
hour for the old app to take the money for its last lesson. Only the copy, the load and the import's commands were ever timed. The rest is a guess, so keep to
the 1 am to 5 am in the announcement. Whether it starts earlier is Joshua's to say (Q97).

| Step | Minutes | Known from | Done at about |
|---|---|---|---|
| 1. The last charges and the payout | up to 60 | not timed | 2:00 am |
| 2. The snapshot | 10 | not timed | 2:10 am |
| 2. The last copy | 13 | timed on 12 Dec | 2:23 am |
| 4. The load. The jobs go off meanwhile (step 3) | 6 | timed on Google, 5 min 32 s | 2:29 am |
| 5. Close v2, the backup, empty it, the staff list | 7 | a guess: the backup isn't timed on Google | 2:36 am |
| 6 to 8. `dry`, `write`, `fill-dry`, `fill`, `cards-dry`, `cards-write`, `check` | 20 | the commands took 24 to 45 s each on Google, the two for the cards not timed there. Starting each one and Claude's reading are a guess | 2:56 am |
| 7. One real card, before the check | 10 | a guess | 3:06 am |
| 8. The checks by hand | 20 | a guess | 3:26 am |
| The last look, then the old app's holds | 11 | a guess | 3:37 am |
| 9. The jobs on | 10 to 15 | not timed on Google | 3:50 am |
| 9. Watching for 10 minutes, the reviewers, "Open HiCoach" | 13 | the 10 are fixed, the rest a guess | 4:05 am |

The photos and videos (step 9b) aren't in it: they can wait for another day. Nor is the time the stores need.

From the first rehearsal. Each time is from starting the job to its end.

| Step | Time |
|---|---|
| Restoring the copy | not timed for the 17 Dec copy; the 12 Dec one took 5 min 32 s |
| Dry run of the import | 32 s |
| The import | 45 s |
| Dry run of the fill forward | 26 s |
| The fill forward | 28 s |
| The check | 24 s |

From Claude's machine, 23 Dec 2026: the live commands, walked in the order of this page with stand-ins for Google Cloud and
Airwallex and a made-up v1 of the same size (948 logins, 58 coaches, 716 students, about 880 bookings, 4,395 messages). Three times,
twice while the machine was busy with other work. They show that no step is slow in itself. They aren't Google's times.

| Step | Quiet | Busy |
|---|---|---|
| `live load` | 3 s | 5 s |
| `live cards-lookup` (43 cards, a stand-in for Airwallex) | 2 s | 5 s |
| `live import empty` | 5 s | 8 s |
| `live import dry` | 4 s | 10 s |
| `live import write` | 4 s | 9 s |
| `live import fill-dry` | 2 s | 9 s |
| `live import fill` | 2 s | 10 s |
| `live import cards-dry` | 1 s | 6 s |
| `live import cards-write` | 1 s | 6 s |
| `live import check` | 2 s | 5 s |
| `live import files-dry` (12 videos of 6 MB, 24 photos) | 2 s | 5 s |
| `live import files-write` | 2 s | 5 s |
| Jobs on, until they answer | 17 s on 24 Dec, with all that the release does first | 5 s |
| `reviewers:reset` | | 5 s |

On 24 Dec 2026, with 60 cards in the list: `cards-lookup` 1 s, `load` 1 s, `empty` 2 s, `staff` 2 s, `dry` 5 s, `write` 5 s, `fill-dry` 3 s, `fill` 3 s,
`cards-dry` 2 s, `cards-write` 2 s, `check` 2 s, `files-dry` 2 s, `files-write` 2 s, `reviewers` 4 s, jobs off 7 s. The first six emails went out 4 minutes
after the jobs were on. Back after the "Go": `empty` named two cards with money held, and emptied v2 once it was given both and the number of rows.

On 26 Dec 2026, with 47 cards, the longer of two walks: `cards-lookup` 1 s, `load` 2 s, `empty` 2 s, `staff` 1 s, `dry` 4 s, `write` 4 s, `fill-dry` 4 s,
`fill` 4 s, `cards-dry` 2 s, `cards-write` 2 s, `check` 2 s, `credit` 2 s, `statements-dry` 2 s, `statements-write` 2 s, `files-dry` 3 s, `files-write` 3 s,
`reviewers` 3 s. The jobs answered after 3 s, the first emails came within a minute, and the jobs were off again in 2 s. `empty` then named 23 cards
with money held.

Not walked, because they need the real thing: everything on v1, Google Cloud's own waiting, the stores, a Google sign-in, a real
card, a payout and a push to a phone. An old password was tried and works.

**With more people than today.** Measured 23 Dec 2026 on Claude's machine (4 processors, 15 GB of memory, nothing else running, v2's
and v1's databases on the same machine), on made-up data of the real size (948 logins, 58 coaches, 716 students, 4,395 messages) and of 3
and 10 times that. More weekly lessons run in it than in the real one. Each time is the whole command, starting Rails included (1 to 2 s).

| Command | Real size, 2 processors | 4 processors | 3 times, 2 processors | 4 processors | 10 times, 2 processors | 4 processors |
|---|---|---|---|---|---|---|
| `import dry` | 7 s | 6 s | 13 s | 15 s | 50 s | 52 s |
| `import write` | 6 s | 6 s | 14 s | 15 s | 50 s | 52 s |
| `import fill-dry` | 5 s | 5 s | 8 s | 9 s | 28 s | 29 s |
| `import fill` | 5 s | 5 s | 8 s | 10 s | 30 s | 28 s |
| `import cards-dry` | 14 s | 14 s | 38 s | 38 s | 125 s | 127 s |
| `import cards-write` | 14 s | 14 s | 39 s | 39 s | 126 s | 128 s |
| `import check` | 2 s | 2 s | 3 s | 2 s | 6 s | 6 s |

- More processors don't help: each command does one thing at a time.
- **The slowest three:** the saved cards, then the import, then the weeks ahead. The cards' time is nearly all waiting: Airwallex is asked
  about one card after another, and the stand-in took 0.3 s for each. The real one's speed isn't known.
- Inside the import the slowest three are the chats (1.4 s at the real size, 3.9 s at 3 times), past lessons (0.9 and 3.0 s) and students
  (0.6 and 2.0 s).
- **What was slow, and is repaired:** the check. Postgres counts its tables by itself now and then. When it did so while the import was
  still writing, it noted 0 rows, and the check then took 19 to 24 s at the real size, and at 3 times the size it was stopped after 9
  minutes, not finished. Whether it happened was chance. Now `import write` has the tables counted again at its end. That changes no
  row: the whole of v2 was the same before and after. With the repair the check took 2 s at the real size and at 3 times. Google's 24 s may have been this
  **(not checked)**.

## The first rehearsal (21 and 22 Dec 2026)

On the copy of 17 Dec, loaded into `v1_copy`. The dry run was on 21 Dec, the rest on 22 Dec, with the code
the rehearsal site had on 21 Dec.

| | In v1 | Moved | Left out |
|---|---|---|---|
| Logins | 948 | 768 | 180: 84 closed, 91 never confirmed, 3 staff, 2 test |
| Coaches | 58 | 29 | 29: 28 deleted, 1 whose login did not move |
| Students | 716 | 658 | 58: 56 deleted, 2 whose login did not move |
| Credit balances | 30 | 26 | 4: 3 empty, 1 whose coach did not move |
| Packages on sale | 26 | 17 | 9: 6 deleted, 3 outside 2 to 100 hours |
| Weekly lessons | 38 | 5 | 33: 28 not running, 2 never accepted, 3 whose next time has passed |
| Upcoming bookings | 4 | 4 | 0 |
| Past bookings | 824 | 816 | 8: 6 still open after their end, 1 closed account, 1 whose student did not move |
| Chats | 515 | 249 | 266: 172 with staff, 70 with no text to move, 24 where a person did not move |
| Messages | 4,395 | 4,030 | 365: 332 in those chats, 33 with no text |

- The fill forward made 17 lessons for the 5 weekly lessons and reserved 1,020 minutes of credit for them.
- The check: 4 of 4 upcoming bookings the same in v2; 18 weeks of weekly lessons, each with a lesson; no
  date with two lessons; no balance with more taken than it holds; no refund owed. "Every number passes."
- All 768 email addresses were replaced and all 658 phone numbers blanked.
- **The age of the copy changes the counts.** v1's copy stands still and the clock does not. The 3 weekly
  lessons whose next time has passed are only this: the same test on the same copy found none on 18 Dec
  (query 8.57), 2 on 21 Dec and 3 on 22 Dec. On the night the copy is fresh, so expect them to move. Run a
  rehearsal within a day of taking its copy.
- The 2 never accepted move from now on, waiting for their coach's answer (Joshua, 22 Dec 2026). A coach has
  at least a week from the import to answer; after that the request lapses and the student is told. Tell
  those coaches once v2 is live.
- No wallet lacked an expiry date, and no upcoming credit lesson lacked a usable wallet.

## After the night

- The read-only copy of v1 is the record for everything the import left out: lessons of people who
  closed their v1 account (Joshua, 21 Dec 2026), bookings refunded by hand, v1's payment history. The
  spec keeps the AWS copy 30 days; an archive copy is then kept for the retention period
  (`docs/data-retention.md`; the findings, section 5).
- Coaches the old app hid from its search come in out of Find a coach (`stays_out_of_find_a_coach` in the import's
  report). They aren't told. Any of them who wants new students turns on "Show me in Find a coach" in Settings.
- `v1_imports`, and the Google and Apple ids kept aside, have no keeping time yet. That row of
  `docs/data-retention.md` is approved text and waits for Joshua.
