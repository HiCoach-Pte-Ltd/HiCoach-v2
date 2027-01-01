# The live server: making it, watching it, going back

**Nothing here exists yet (23 Dec 2026).** One script makes it, `deploy/live/setup.sh`. Claude can't sign in to Google Cloud, so the
script has only run against a stand-in for it ("How this was checked", near the end). Lines marked **(not checked)** come from memory or from a page
Claude couldn't open.

`cutover.md` is the night itself. `joshua-steps.md`, O, is the stores. The order of everything, from today to the week after the move, is
one table at the top of `joshua-steps.md`, with what costs money from when and what can't be undone.

Never paste a password or a key into a chat, an email or the repository. The repository is public: anyone can read this page.

## In short

- The live server is a second, separate set of the same parts as the test site, in Singapore, in a Google Cloud project of its own.
- It costs roughly US$130 to US$200 a month. Google's Singapore price for the database couldn't be read.
- **Your own time is about 1 hour 40 minutes, in eight steps** (Claude's estimate; the draft before this took about 3 hours). They don't have to be on one day.
- Until step 6 the jobs are off: no lesson is charged, nobody is paid and no notice goes out. One thing does work without them: **somebody
  who books a lesson within 6 days has its price held on their card at once** ("What works while the jobs are off").
- You start each release by hand: a version you type, or `newest` for what the test site runs.
- **Why you:** each step needs your sign-in at Google Cloud, GoDaddy, Apple, Airwallex or GitHub, and Claude has none of them.

| Step | Your time | Waiting | What has to be there first |
|---|---|---|---|
| 1. Make it | 10 minutes | 20 minutes. **Costs start here** | Your answers to 4 and 5 below, and Airwallex's approval of the real account |
| 2. Six records at GoDaddy | 10 minutes | Up to an hour, for the certificate | Step 1 |
| 3. Google, Apple and GitHub | 20 minutes | Claude's pull request | Step 1 |
| 4. The first release, then two more records at GoDaddy | 15 minutes | 20 minutes | Steps 2 and 3 |
| 5. hicoach.app moves | 10 minutes | 15 minutes | No red line after step 4 |
| 6. The word list, jobs on, what the reviewers need | 25 minutes | 10 minutes | Step 5, the list of offensive words you approved, and part 1 of [before-anybody-pays.md](before-anybody-pays.md) |
| 7. The alerts | 5 minutes | | Step 6 |
| 8. A test restore | 5 minutes | 15 minutes | Step 1 |

Afterwards, whenever you like, `bash live.sh check` lists what is right and what isn't. It changes nothing.
Before the night, `bash live.sh ready` says whether everything for it is there (`cutover.md`, "Have beside you on the night").

## Questions for Joshua

**Only 4 and 5 are still open.** You said yes to the others on 24 Dec 2026, as recommended, and the script is set to those answers. For another answer to 2, 3 or 4, put
the word in the last column in front of the command in step 1.

| | Question | Recommended | To choose the other |
|---|---|---|---|
| 1 | A project of its own, `hicoach-live`? | Yes ("Why a project of its own") | Tell Claude |
| 2 | A load balancer, about US$18 a month, so hicoach.app can show both the website and the student pages? | Yes. Without it the student pages need an address of their own, which you decided against ("not `student.hicoach.app/home`") | `LOAD_BALANCER=no` |
| 3 | One database machine, or a second that takes over by itself if the first fails? With one, a failed machine means the site is down until Google restarts it | One to start, two once coaches depend on it daily. The second is about US$50 more a month | `SECOND_DATABASE=yes` |
| 4 | Is about US$130 to US$200 a month right, with an email at US$250? | Yes | `ALERT_USD=300` |
| 5 | Who gets the alerts, besides you? | One more person who can call you | Step 7 asks |
| 6 | hicoach.app moves before the stores' reviews. "Find a coach" on every page of the website leads to `/explore`, so a visitor could join early and be deleted on the night. Shall that page stay closed until the night? | Yes. It says "page isn't here", as it does today, and step 10 of the night opens it. The stores' reviewers use the app, which doesn't need it | After step 1: `bash live.sh explore open` |
| 7 | Real card payments on during the stores' reviews? | Yes, so the reviewers see the app people will get. Only the coach of step 6 can be booked | Tell Claude before step 6 |
| 8 | Backups reach back 14 days, but to an exact second only for the last 7, the most this kind of database allows. `docs/data-retention.md` says "14 days (point-in-time recovery inside that)". Is that all right? | Yes. All 14 days to the second needs Google's dearer edition | Tell Claude |

## Step by step

Steps 1, 4 and 6 to 8 have a paste. It goes in **Cloud Shell**: open `https://shell.cloud.google.com`, signed in as the owner of the
project `hicoach-app`. Paste, press Enter, and if a box says "Authorize", press it.

**If a paste stops,** it says `STOPPED` and why. What it made stays. Paste the same command again: it goes on from there, makes nothing twice and never
replaces a key. If it stops at the same place twice, copy the last ten lines to Claude. They hold no key.

### 1. Make it (10 minutes, then 20 of waiting; costs start here)

Have ready, from the **real** Airwallex account and not the sandbox:

- the **Client ID** and **API key**, made as in `joshua-steps.md`, U. It says which six boxes to tick: Airwallex no longer makes a key that
  may do everything, and a forgotten box stops cards or payouts;
- the **secret key** of a webhook, made as in `staging.md`, step 9, with the address `https://api.hicoach.app/webhooks/airwallex` and the same
  events. That address doesn't answer yet. If Airwallex won't take it for that reason, leave this one for step 4 **(not checked)**.

Get the script:

```sh
curl -fsSL https://raw.githubusercontent.com/HiCoach-Pte-Ltd/HiCoach-v2/main/deploy/live/setup.sh -o live.sh
```

If that says `404`, the repository is private already. Open `deploy/live/setup.sh` on GitHub, press **Download raw file**, then in Cloud Shell the three dots → **Upload**, and
paste `mv setup.sh live.sh`.

Then:

```sh
bash live.sh make
```

It says what it will make and what that costs, and waits for you to type `yes`. Then it asks for each key. Nothing shows while you paste one. It
asks Airwallex whether the keys are right, which moves no money. Pressing Enter leaves a key for later (`bash live.sh keys` asks again). After the last question you can leave it
alone, with the window open.

**What you should see:** a list of `OK` lines, some `later`, none `RED`, then six records for step 2, and two that wait for step 4.

**When a line is red:** it says what to do. If it doesn't, copy the list to Claude.

**To undo it:** `bash live.sh take-away` ("Taking it away again"). Forgotten, it costs about US$80 a month whether anyone uses it or not, nearly all of it
the database and the front door.

### 2. Six records at GoDaddy (10 minutes, then up to an hour of waiting)

**GoDaddy → My Products → hicoach.app → DNS → Add new record**, six times, copied from the end of step 1 (`bash live.sh records` shows them
again): four **CNAME** and two **A**. TTL: the shortest it offers. The two **AAAA** records it shows below them wait for step 4.

**Only add. Don't touch `@`, `www` or anything else that is there**: `@` and `www` are the website, and they move in step 5. If GoDaddy says that a record named
`_acme-challenge` exists already, stop and send Claude a picture of the list.

**What you should see:** after an hour, `bash live.sh check` says "The certificate is ready". **If it doesn't after 2 hours**, send Claude its list.

**To undo it:** delete the six. Nothing uses them until step 4.

### 3. Google, Apple and GitHub (20 minutes)

**Google.** `https://console.cloud.google.com`, project **`hicoach-app`** (not the new one) → **APIs & Services → Credentials**. Open the web client the test
site uses: its ID is the value of `STAGING_GOOGLE_WEB_CLIENT_ID` in GitHub. Under **Authorized JavaScript origins** add `https://hicoach.app`,
`https://admin.hicoach.app` and `https://coach.hicoach.app` (it is there already if you did `joshua-steps.md`, X), then **Save**. Don't make a new client: the phone apps are built with this one.

**Apple.** `https://developer.apple.com/account` → **Certificates, Identifiers & Profiles → Identifiers** → HiCoach's Services ID → **Sign in with
Apple → Configure**. Add:

- the domains `hicoach.app`, `api.hicoach.app` and `coach.hicoach.app` (X added the last one, and its return address);
- the return addresses `https://hicoach.app/auth/apple` (the student pages), `https://api.hicoach.app/api/v1/sessions/apple/callback` (Android) and
  `https://coach.hicoach.app/` (the coach app in the browser, with its last `/`).

**Add, don't replace**: the test site's addresses and v1's stay. Then, under **Services → Sign in with Apple for Email Communication**, check that
`hicoach.app` is there as a sender. Without it, codes to Apple's private addresses don't arrive. The clicks, and how to try it: `joshua-steps.md`, V.

**GitHub.** The HiCoach-v2 repository:

1. **Settings → Secrets and variables → Actions → Variables → New repository variable**. Name `LIVE_RELEASER`, value your own GitHub user name. Without it
   nobody can release, and with it only you can.
2. Make the repository private, as you decided on 23 Dec 2026. **Read "What private costs" first, just below: it can stop the checks and the releases.** Then: **Settings → General**, at the
   bottom **Change visibility → Make private** **(not checked)**.
3. Tell Claude "step 3 is done", with the list from `bash live.sh check`. Claude adds the release workflow by a pull request, from the draft in
   `docs/deploy/live-workflow.yml`. You merge that one.

**What private costs.** GitHub runs the checks and the releases for nothing while the repository is public. For a private one each plan has a limit a month:

| | Included each month | In minutes |
|---|---|---|
| GitHub Free, for an organization | US$12 | about 2,000 |
| GitHub Team | US$18 | about 3,000 |
| **What HiCoach used from 1 to 23 Dec 2026** | **about US$160** | **about 27,000**, half of them on 22 and 23 Dec |
| An ordinary month, without the many agents (Q39) | About US$37 | About 6,200, so about US$19 to US$25 is yours to pay |

Over the limit, each minute costs US$0.006 **if the organization has a way to pay. If it hasn't, GitHub stops every check and every release until the next month**, and the
release of the live server is one of them. So before you press it:

1. Look at the plan and at the way to pay: the organization's **Settings → Billing** **(not checked: Claude can't see either)**.
2. Tell Claude what you found. You decided on 24 Dec (Q39): switch once the many agents have stopped, with a way to pay set up first. Not there yet? Go on with "Tell Claude
   "step 3 is done"", above, and come back to this one.
3. Tell Claude the day before. A private repository gets slower machines from GitHub (2 processors in place of 4), and a check that runs into its time limit is
   stopped and shows red although nothing is wrong. Claude raises the limits of the app's and the server's checks first, by a small pull request that you say yes to.
   On 26 Dec 2026 the app's check took up to 14 of its 15 minutes, and the server's up to 14 of its 20.

The limits and the price were read on 23 Dec 2026 in the text GitHub publishes its help pages from. The use is an estimate: Claude added up the minutes of about 240 of the month's 5,372
runs, picked at random. The checks have been shorter since 23 Dec (#1160), and that isn't counted here.

**To undo it:** delete the variable, and take out the origins, domains and return addresses you added. All of it but the minutes above costs nothing.

### 4. The first release (15 minutes, and 20 of waiting)

1. GitHub → **Actions → Live → Run workflow**, on `main`. Type `RELEASE LIVE` in the first box. **The jobs**: `off`. **Which version**: type `newest`, which is what
   the test site runs. Leave the rest as it is. Press **Run workflow**. Later, an empty box means the version that is live already.
2. **What you should see:** a green run. Its summary names the version. If it says "skipped", the words or your user name weren't right, and nothing happened.
3. If you left Airwallex's webhook for later, make it now: the address answers. Then `bash live.sh keys webhook`, and run the workflow once more.
4. Put yourself on the staff list. It asks for your @hicoach.app address:

   ```sh
   bash live.sh staff
   ```

5. Open `https://admin.hicoach.app` and sign in with your HiCoach Google account. You should see an empty chat list.
6. Look at everything:

   ```sh
   bash live.sh check
   ```

   **What you should see:** no `RED`. "The jobs are OFF" is right for now.
7. **Two more records at GoDaddy, only when item 6 has no `RED`.** Add the two **AAAA** records, `api` and `admin`, as `bash live.sh records` shows them. They are for phones that reach the internet by IPv6 ("Why two addresses",
   below). After 10 minutes `bash live.sh check` says `OK` for both.
   **To undo it:** delete the two. Phones then come by the A records, as before.

**When the run is red:** "What may go wrong", below.

**To undo it:** the paste below takes the web server away, and the workflow makes it again. The data stays. Forgotten, the web server costs US$13 a month when quiet.

```sh
gcloud run services delete hicoach-live-web --project hicoach-live --region asia-southeast1
```

### 5. hicoach.app moves to the front door (10 minutes; visitors see nothing)

Do this before the app goes to the stores: their forms need `https://hicoach.app/account/close` to open, and links inside the app lead to
hicoach.app. v1's app talks to its own server, not to this address **(not checked: ask Claude to look for `hicoach.app` in v1 first)**.

1. `bash live.sh check` must say "hicoach.app's website and student pages both work through the front door". It opens eight addresses of both, and looks that the two files that let
   links open the app name the app. **If that line is red, stop.** Nothing has moved, so nothing is broken.
2. In GoDaddy, take a picture of the whole record list. That picture is the way back.
3. Change the **A** record named `@` to the fixed address (the value of your **A** record `api`). If there are two, change one and delete the other. Change `www` to an
   **A** record with the same address.
4. Now the same for IPv6, straight after: the **AAAA** record named `@` gets the value of your **AAAA** record `api`. If there is none, add it. If there are two, delete the other. Add one for
   `www` too. An old one that stays takes phones to the old place, whatever the A record says.
   **Leave every MX and TXT record, and `coach`, as they are**: MX is HiCoach's email.
5. After 15 minutes open `https://hicoach.app` (the website), `https://hicoach.app/home` (sign-in) and `https://hicoach.app/explore` ("page isn't here", until the night), also on a
   phone with Wi-Fi off. `bash live.sh check` then says "hicoach.app has moved to the front door", and the same for `www`.

**To undo it:** put the records back as in the picture, and delete each AAAA record that isn't in it. It takes about 10 minutes to reach everyone.

From here on, **never take the live server away while hicoach.app points to it**: the website goes through it. The script refuses.
The website's "Student or parent" sign-in still opens the test site after this step, and stays so until the night ("Step 10, the website's sign-in", below): changed
now, it would lead visitors to join before the emptying.

### 6. The word list, jobs on, and what the reviewers need (25 minutes)

Items 1 to 4 have to be done **before the apps are sent for review**. **From item 2 on, a real card can be charged:** go through
part 1 of [before-anybody-pays.md](before-anybody-pays.md) first. **Never switch the jobs on while the rehearsal's people are on the live server:** they would get emails.

**First tell Claude "the live server is up, start the store build".** Item 3 needs that app on your phone, and it takes up to an hour. Claude changes two values in Codemagic
before it starts: `API_BASE_URL` becomes `https://api.hicoach.app`, and `APPLE_REDIRECT_URI` becomes `https://api.hicoach.app/api/v1/sessions/apple/callback`.
A build from before that talks to the test site for good.

1. **The list of offensive words.** Apple asks an app with a chat for a filter (its rule 1.2), and HiCoach's checks nothing until your list is on the live server. Save the list you
   approved as `words.txt`, one on each line. In Cloud Shell: the three dots → **Upload**, then the paste below, which deletes the upload once it is kept. **The list never
   goes in the repository or in a chat.**

   ```sh
   bash live.sh keys words
   ```

2. **The jobs on.** GitHub → **Actions → Live → Run workflow**, on `main`. **Type RELEASE LIVE** in the first box: without those two words the run is skipped and nothing happens.
   **The jobs**: `on`. Press **Run workflow**. Nobody has to approve it after that. The run waits until the jobs answer. The word list works from this release on.
3. Make the two sign-ins for the stores:

   ```sh
   bash live.sh reviewers
   ```

   It says where to read their two passwords, which were made in step 1. Type them into the stores' forms (`joshua-steps.md`, O, item 3). Then sign in on
   your phone as each of the two, with the build for the stores.
   **Then see one real push, between 8 am and 10 pm:** sign in as Coach Sample again, allow notifications, and close the app. In the panel open their chat with
   Student Sample and send a line. It should show on your phone within a minute. Coach Sample's page in the panel, "Phone notices", says what happened to it. "Sent" means that
   Google took it. "Failed", or no line at all: copy that part to Claude. The test site can't show this, because there the web server sends the pushes, and here the jobs worker does.
4. **At least one real coach in Find a coach**, once part 2 of [before-anybody-pays.md](before-anybody-pays.md) is right, so after item 5 and step 7. Without one the reviewer finds it empty: Coach Sample isn't shown there. A coach shows once they have a sport with a rate and weekly hours, and
   "Show me in Find a coach" is on. Look in the app to see them: on the website that page is closed until the night.
   You can be that coach, or a coach who agreed to it. **Don't put a coach on the staff list for this**: staff can read everybody's chats. Send Claude their name. The night's emptying
   names everybody who joined, deletes this coach's page with the rest, and needs to be told that they are expected. Until then anybody who finds the page can ask them for a lesson.
5. Email: use "Forgot password?" with an address that has joined the live site, and see the code arrive.
6. Apple Pay and Google Pay: `staging.md`, steps 13 and 14, in the **real** Airwallex account. After each one add its variable in GitHub, as in step 3, with the value
   `1`: `LIVE_APPLE_PAY` or `LIVE_GOOGLE_PAY`. Then run the workflow with the jobs `as they are`. PayNow: `joshua-steps.md`, W. Cards work without all three.

**To undo it:** run the workflow with the jobs `off`. Forgotten, the jobs worker costs US$36 a month, and it charges real cards and sends notices to whoever is there.
The two sign-ins cost nothing, and the night's emptying removes them.

### 7. The alerts (5 minutes)

```sh
bash live.sh watch
```

It asks for your email address and a second person's, and makes the six alerts in "Watching it". It can be run again to add a person. With the jobs off it makes five and
says so.

**To see one work:** run the workflow with the jobs `off`. An email should come within about 10 minutes. Then turn them `on` again.

**To undo it:** `https://console.cloud.google.com`, project `hicoach-live` → **Monitoring → Alerting**, and delete them. They cost under US$2 a month.

### 8. A test restore (5 minutes and 15 of waiting, now and then twice a year)

A backup nobody has restored is only a hope. This copies the database as it was an hour ago, beside the live one, and never touches the live one:

```sh
bash live.sh restore-test
```

To look inside: **Cloud SQL → hicoach-restore-test → Cloud SQL Studio**, database `hicoach_production`, user `hicoach`, password in Secret Manager
(`live-database-password`). Run `SELECT count(*) FROM users;`. **What you should see:** the number of people there were an hour ago. Then:

```sh
bash live.sh restore-done
```

**Once, before anybody uses the live server:** between the two pastes, let HiCoach look at the copy and come back. It is the only try of "The data is gone or wrong" (`bad-days.md`) on
Google. The steps: [not-seen-yet.md](not-seen-yet.md#going-back-an-hour-tried-once-in-row-17-45-minutes).

**`restore-done` is the undo.** Forgotten, the copy costs about US$1.80 a day and holds everybody's details. `bash live.sh check` shows a red line while it is there.

### Google Calendar and Apple's key (each can wait)

After each, run the workflow again with the jobs `as they are`, because a server reads a new key only when it is released.

- **Google Calendar.** Project `hicoach-app` → **APIs & Services → Credentials → Create credentials → OAuth client ID**, type **Web application**, name `HiCoach live
  calendar`, **Authorized redirect URI** `https://hicoach.app/calendar/google/return`. Then `bash live.sh keys calendar`, which asks for its ID and secret. Google's approval is in
  `staging.md`, step 11, and takes days. Until then the Google Calendar row isn't shown.
- **Apple's key for closed accounts.** After `joshua-steps.md`, P: `bash live.sh keys apple` copies it from the test site. Accounts still close without it.

## What may go wrong

| What you see | What it is | What you do |
|---|---|---|
| "HiCoach didn't start: Not set: …" in the log | A setting or key is missing, so the new version refused to start. **The version before keeps showing the site, but the jobs are off if they were on** (`releases.md`, "Red, and the jobs are off"). The sentence names each one and never shows what a key holds | `bash live.sh check`, then `bash live.sh keys` for a key it calls missing. For anything else copy the sentence to Claude |
| The workflow stops at "The web server" | Most often the line above. To see it: `https://console.cloud.google.com`, project `hicoach-live` → **Logs Explorer**, search `"HiCoach didn't start"`, **Run query** | As above, then the workflow again with the jobs `as they are`. Choose `on` only if the summary of the red run says **THE JOBS ARE OFF**. On a first release nothing was running before, so nothing is lost |
| The workflow stops at "The jobs worker", after 5 minutes | The same sentence, from the jobs. **The jobs don't run meanwhile** | The same search, then the workflow again with the jobs `on` |
| "There is an issue connecting to your database with your username/password" in the log | **The password isn't wrong.** The database had too many connections open, and Rails words it this way | Don't change the password or run `make`. It passes by itself within minutes. Tell Claude if it comes back |
| "The webhook's key is only a stand-in" | Airwallex's real key was left for later. HiCoach refuses every message from Airwallex until it is there | `bash live.sh keys webhook`, then the workflow again |
| Google won't make the database, and names a "flag" | One of its three settings isn't accepted | Nothing was made. Copy the line to Claude: it is one line in the script |
| Google won't make the way to the web server (step 1, "The front door") | It may want the web server there first **(not checked)** | Do step 4, then `bash live.sh make` again |

## What works while the jobs are off

The web server does these by itself, jobs or no jobs:

- it saves a card, and takes the money for a package somebody buys;
- **it holds the price of a lesson, or of a place in a class, within 6 days on the card, at the moment of booking.** The money isn't taken: a job takes it after the lesson. If the booking is
  taken back or the coach says no, a job lets the hold go. With the jobs off neither happens, so the money stays held until the
  jobs run or the bank drops the hold, after about 7 days on most cards.

**No email goes out while they are off, a sign-in code neither.** So nobody can set a new password then, and somebody from the old app who comes with Google or Apple for the first time can't get in.

What that means between the first release and the night:

- **Steps 4 and 5, jobs off.** There is no coach to book, so nothing can be held. Don't add a coach or book with a real card before step 6.
- **From step 6 to the night, jobs on.** A reviewer, or a stranger, who adds a real card and books the coach of step 6 has the price held at once like anyone, and is charged after the
  lesson if the coach accepts. So say no to requests you don't mean to teach: the hold is then let go.
- **The night, from step 5 to the go.** HiCoach is closed, and only staff and the people you let in can sign in (`cutover.md`, step 5). What they book holds their card at once. After a go that
  is an ordinary booking. After a no-go it is a hold for a lesson that won't be there: `cutover.md`, "If it is a no-go", says what to do.

## Watching it

`bash live.sh watch` makes these (step 7). The email about the bill is made in step 1.

| If this happens | You are told by | Within about |
|---|---|---|
| The site is down | "HiCoach: the site is down" | 5 minutes |
| The jobs stop: no charges, no notices | "HiCoach: the jobs have stopped" | 10 minutes |
| Something fails while the site carries on | "HiCoach: something failed". Copy the line to Claude (`joshua-steps.md`, L, with the project `hicoach-live`) | A minute, then hourly at most |
| The database has more than 185 of its 200 connections open for 5 minutes, its disk is over 80% full, or it is over 90% busy for 15 minutes | One alert for each | 10 to 20 minutes |
| Money stops moving: a payout for 3 days, a refund for 7, or a lesson or class not settled a day after it ended | "HiCoach: something failed", once for each ("Money that has stopped moving") | The next morning, 9:13 am |
| A lesson is still on with no money held after its deadline | "HiCoach: something failed", once for each lesson | Under 2 hours |
| A lesson, class, package, refund, payout or bank dispute fails in every run | A number behind "Timed work" in the admin panel, with its name on that page. An unexpected error is in "HiCoach: something failed" too | 3 hours |
| Less was taken than a lesson costs, because it was made longer while the bank was approving the payment | "HiCoach: something failed", once for each lesson ("was taken and ... was to be paid") | A minute, then hourly at most |
| Airwallex's messages are refused, for example because its webhook's secret changed | "HiCoach: something failed" ("Airwallex's messages are refused") | An hour |
| Airwallex refuses for a day to say anything about a dispute it told HiCoach of | "HiCoach: something failed", once a week for each dispute ("Airwallex refuses to say how") | A day; two nights for one that is over |
| Airwallex refuses for a day to give its list of disputes, or gives one that can't be read whole. HiCoach reads it for a dispute whose first message got lost | "HiCoach: something failed", once a week ("HiCoach can't read Airwallex's list of disputes") | A day |
| Somebody reports a chat, a coach or a review | An email to hello@hicoach.app, with a link (`docs/staff-handbook.md`, section 8) | 15 minutes |
| A bank's dispute has a day to answer by | An email to hello@hicoach.app, with a link | 15 minutes |
| Disputes, disagreements, failed refunds, payouts to approve or cases on Unpaid still wait | One email with the counts, to hello@hicoach.app | Each morning, 8:39 am |
| Airwallex moved other money than HiCoach has, also one cent | "HiCoach: something failed" ("Airwallex and HiCoach differ"), at most one a day | Two mornings later, 9:43 am |
| Google Maps passes its 10,000 free requests of a month, for distances, place suggestions or place look-ups | "HiCoach: something failed", once a month for each ("Google Maps bills the rest"). Nothing stops, and there is nothing to repair | A minute, then hourly at most |
| The app or a page crashes | Sentry, once it is on (`joshua-steps.md`, N) | A minute |
| The month's bill reaches half, 90% or all of US$250 | Google's billing. It only tells you; it stops nothing | A day |

What to do then, and what never to do: `bad-days.md`.

Addresses of personal links are left out of Google's request list: step 1 sets that, and `check` looks at it. HiCoach's own lines ("Started GET") stay, without the code. **To undo it:**
`gcloud logging sinks update _Default --project hicoach-live --remove-exclusions=link-codes`

### Every timed job

What `backend/config/recurring.yml` starts by itself while the jobs are on, in Singapore time. "Timed work" in the admin panel lists only the eight that
move money or ask about it; the last column says which. An unexpected error in any other is in "HiCoach: something failed".

| Job | When | What it does | On "Timed work" |
|---|---|---|---|
| `lapse_requests` | Every minute | Requests, lesson links and reports whose time is up are closed or accepted. Reminders, and urgent emails that couldn't go |  |
| `card_charges` | Every 5 min | Lessons that ended, and late cancellations, are charged | Yes |
| `card_holds` | Every 5 min | The price of lessons in the next 6 days is held. A lesson with no card in time is cancelled | Yes |
| `class_payments` | Every 5 min | The same for classes | Yes |
| `cancel_small_classes` | Every 5 min | A class with too few students is cancelled |  |
| `payouts` | Every 5 min | Approved payouts are sent, and asked after | Yes |
| `refresh_rain` | Every 5 min | Rain on the lesson cards, and rain notices |  |
| `card_refunds` | Every 10 min | Refunds are sent, and asked after | Yes |
| `give_class_places` | Every 10 min | Open places go to a class's waiting list | Yes |
| `lost_jobs` | Every 10 min | Work cut off by a release or a stopped machine is done once more |  |
| `report_alert` | Every 15 min | Emails staff about something reported, and about a bank's dispute with a day to answer by |  |
| `calendar_busy_times` | Every 15 min | Google Calendar is read, and lessons are written to it |  |
| `package_credits` | Hourly, at 9 past | Packages renew. Credit that ended pays the coach. The notice 14 days before credit ends | Yes |
| `clear_solid_queue_finished_jobs` | Hourly, at 19 past | Finished work is cleared from the list |  |
| `money_watch` | Hourly, at 21 past | Does Airwallex answer, do its messages come in, is a lesson on with no money held |  |
| `disputes` | Hourly, at 33 past | Airwallex is asked where each bank dispute stands | Yes |
| `clear_ended_sign_ins` | 3:11 am | Ended sign-ins are deleted |  |
| `clear_old_records` | 3:13 am | What the retention list says is old is deleted. Accounts not used for 3 years are emailed, then closed |  |
| `extend_series` | 3:17 am | Weekly lessons are booked 4 weeks ahead |  |
| `extend_weekly_classes` | 3:23 am | The same for weekly classes |  |
| `clear_email_codes` | 3:29 am | Old email codes are deleted |  |
| `day_hours` | 3:32 am | Each coach's day is saved, and old busy times are deleted |  |
| `clear_invited_students` | 3:41 am | Names on invite lists go after 90 days |  |
| `clear_place_positions` | 3:47 am | Map positions go after 30 days |  |
| `clear_failed_jobs` | 3:49 am | Old failed work is cleared from the list |  |
| `clear_disagreement_files` | 3:53 am | Files sent with a disagreement go after 2 years |  |
| `clear_id_pictures` | 3:43 am | Pictures of IDs that staff have checked, that nobody waits for, or that were never sent, if one is left over |  |
| `trip_start_positions` | 3:59 am | Where a listed coach starts from is looked up again |  |
| `staff_work` | 8:39 am | The morning email to staff: how much waits |  |
| `stuck_money` | 9:13 am | Looks for money that has stopped moving |  |
| `books` | 9:43 am | Airwallex's list is compared with HiCoach's records |  |
| `tell_quiet_iphones` | 10:23 am | A coach whose iPhone calendar has gone quiet is told |  |

## The night: the pastes for the live server

These go with `cutover.md`. Do them only when Claude has read the last dress rehearsal. **For a rehearsal** use the list in `cutover.md`, "The rehearsal, in clicks":
it leaves out what stops the old app, turns the jobs on or releases v2.

**Step 3, jobs off.** Run the workflow with the jobs `off`, and **type the version**: the 40 letters and numbers that `bash live.sh ready` prints. Have them on
paper, and type the same ones in steps 9 and 10. The jobs go first, so they are off even when the run turns red later; its summary says so. `https://api.hicoach.app/up/jobs` must say "Jobs are not running." No lesson is charged and no
notice goes out from here on, but until HiCoach is closed in step 5 a booking within 6 days still holds a card at once ("What works while the jobs are off"). So tell nobody about the new site before the go.

**Get the script.** In Cloud Shell. It is the rehearsal's own script, with `live` as the first word. If the first line says 404, the repository is
private: get it the way `rehearsal.md` says.

```sh
curl -fsSL https://raw.githubusercontent.com/HiCoach-Pte-Ltd/HiCoach-v2/main/deploy/rehearsal/setup.sh -o rehearsal.sh
bash rehearsal.sh live setup
```

This makes a private bucket, a key pair and a read-only login in the live project. It can be done the day before. **What you should see:** a block that starts
`BEGIN PGP PUBLIC KEY BLOCK`. Paste it to Claude: it can only lock a file, not open one.

**Step 4, v1's last copy.** The AWS side is `cutover.md`, step 2: a new snapshot first, then Claude's copy of it, locked with this key instead of the rehearsal's. **The download addresses Claude gives
you work for one hour**, so ask for them only when you are ready to paste. If they run out, ask for new ones: the copy itself stays. Then:

```sh
bash rehearsal.sh live load
```

**What you should see:** "Loaded." and a list of counts. **Stop if** it says STOPPED.

**Step 5, close it, then empty it.** Close first: `https://admin.hicoach.app`, **Close HiCoach**, with "Nobody can sign in either" ticked and the helpers' emails under "Let these people in" (`cutover.md`, step 5,
has each box). It stays closed until you open it in step 9. The emptying deletes everything on the live server. It is for the night, before the import, and never after.

```sh
bash rehearsal.sh live import empty
```

It asks you to type `EMPTY LIVE`, makes a backup, and then checks before it deletes. It refuses, with nothing deleted, when:

- the jobs are on. If they were cut off rather than stopped, it can say so for up to 5 minutes more: wait and run it again;
- anybody is there besides the reviewers, the staff list and people an earlier try brought from v1. It gives the admin page of each;
- there is any payment, saved card, bank account or payout. It names each payment that is still held, taken or sent at Airwallex.

What to do with each is in `cutover.md`, "If it is a no-go", step 3. Once that is done, and Claude has read it, run it again with what it
named, for example:

```sh
bash rehearsal.sh live import empty rows=42 people=1 settled=int_a,int_b
```

A payment goes through by its own id only, never by a number.

**What you should see:** "v2 is empty." Then put yourself on the staff list again (get `live.sh` as in step 1 if it isn't there any more):

```sh
bash live.sh staff
```

**Steps 6 to 8, the import, the cards and the check.** One at a time, each only after Claude has read what the one before printed:

```sh
bash rehearsal.sh live import dry
```

```sh
bash rehearsal.sh live import write
```

```sh
bash rehearsal.sh live import fill-dry
```

```sh
bash rehearsal.sh live import fill
```

Then the saved cards, if Airwallex's list is in Google Cloud (`joshua-steps.md`, Q, step 5). Without it, leave these two out:

```sh
bash rehearsal.sh live import cards-dry
```

```sh
bash rehearsal.sh live import cards-write
```

```sh
bash rehearsal.sh live import check
```

`write`, `fill` and `cards-write` ask you to type `WRITE LIVE`. The last one must end "Every number passes."

**Step 9b, photos and videos**, if the copies are in Google Cloud (`joshua-steps.md`, R):

```sh
bash rehearsal.sh live import files-dry
```

```sh
bash rehearsal.sh live import files-write
```

The cards, the files and the coaches' statements (`cutover.md`, "Before the night") may also be done on a later day, with the jobs on. The other steps refuse then.

**Take v1's copy away, once nothing more has to come from it.** After it no card, photo or video can be moved. So wait for the
second list of cards, for the photos and for the coaches' statements. After a no-go do it straight away. It deletes Airwallex's list too, so before the next try run
`cards-list` again:

```sh
bash rehearsal.sh live remove
```

It prints the one line that deletes the copies of v1's photos and videos, if they are still there.

**To undo each of these:**

| Paste | How to undo it | If you forget it |
|---|---|---|
| `live setup` | `live remove` | Cents a month |
| `live load` | `live remove` | Cents a month, but it is a second copy of everybody's details, so don't leave it. After `remove`, the database's own backups still hold it for up to 14 days |
| `import empty` | The backup it made just before, with Claude beside you. It puts the whole database back as it was | The backup costs cents |
| `import write`, `import fill` | Before the go only: `import empty` | Nothing extra |
| `cards-list` | Run it again with the right file; `live remove` deletes it | Cents a month. Whoever has it and HiCoach's keys could charge those cards, so don't leave it |
| `cards-lookup` | Nothing to undo: it only asks | Nothing |
| `import cards-write` | Before the go only: `import empty` with what it names | Nothing extra |
| `import files-write` | Nothing takes them out in one go. A coach changes their own photo or video in the app | Cents a month in storage |
| `import statements-write` | `gcloud storage rm -r gs://hicoach-live-v1-statements`. Nobody was sent one | Google deletes the PDFs after 30 days |

After the go nothing here can be undone without losing what people did since.

**Step 9, go.** First the old app's holds (`cutover.md`, step 9). Its timed jobs stay until the morning after the release. Then run the workflow with the jobs `on`, and **type the version**, the same as in step 3. The first emails go out within 5 minutes. `https://api.hicoach.app/up/jobs` must say "Jobs are running." Then the reviewers' two sign-ins, if a
store may still look at the app:

```sh
bash live.sh reviewers
```

Look for 10 minutes. Then **Close HiCoach → Open HiCoach** in the admin panel, and only then the release in the stores (`joshua-steps.md`, O, item 10).

**Step 10, coach.hicoach.app.** Run the workflow with **Publish coach.hicoach.app** ticked, and **type the version**, the same as in step 3. The test app needs its own address before the night (`staging.md`, step 2,
"An address of its own"); `bash live.sh check` says whether it has one.

**Step 10, "Find a coach".** Until now it says "page isn't here" on hicoach.app. Once the stores have the release:

```sh
bash live.sh explore open
```

**What you should see:** in some minutes `https://hicoach.app/explore` shows the coaches, and `bash live.sh check` says that it is open. **To undo it:** `bash live.sh explore closed`.

**Step 10, the website's sign-in.** "Student or parent" under "Sign in" opens the test site until this is done. Do it after the stores have the release, once `https://hicoach.app/home` shows the
sign-in page. Claude makes the pull request and **you say yes before it is merged, because merging publishes the website at once**:

1. In `website/build.py`, line 20 becomes `STUDENT_SIGN_IN = 'https://hicoach.app/home'`.
2. In `website/public/index.html`, line 157, the same address replaces the test site's. The full address: a bare `/home` fails two of the website's tests.
3. `python3 website/build.py`, then `python3 website/test_site.py`. The first writes the other pages.
4. **What you should see:** `https://hicoach.app/sign-in`, "Student or parent", opens `https://hicoach.app/home`.

**On the way back there is nothing to put back.** A no-go comes before this step, so the link still opens the test site as it does today. After the release there is no way back to the old app
(`cutover.md`), so the link stays. To undo a slip, undo that pull request: the link is then the test site's again.

## When a crowd comes: the opening

**What to do.** An hour before the message that HiCoach is open goes out, have three servers ready in place of one. In Cloud Shell (`https://shell.cloud.google.com`):

```sh
gcloud run services update hicoach-live-web --project hicoach-live --region asia-southeast1 --min 3
```

**What you should see:** "Done." It makes no new version, and nobody notices it. Then send the message to 200 people at a time, with 5 minutes between two groups: even if all 200
opened it within half a minute, three servers were enough, and that rush was over in under a minute.

**The next morning, back to one:**

```sh
gcloud run services update hicoach-live-web --project hicoach-live --region asia-southeast1 --min default
```

"default" takes the three away, and the one server that each release asks for stays. By Google's help a release in between doesn't change the three.

**What it costs.** The two extra servers for one night: under US$1. **Forgotten: about US$26 a month.** Nothing breaks.

The command comes from Google's own help in Cloud Shell. It hasn't been tried on the live server: do it once, there and back, after the first release (step 4).

**Why three.** Tried on 26 Dec 2026 on Claude's machine with servers of the live size, made-up people and a stand-in for Airwallex that takes half a second. 200 people opened Find a coach, its styles and
a coach's page, while 12 joined the same class, 10 booked the same hour and 8 paid what they owe. Google's own machines weren't tried.

| 200 people come | Servers | Find a coach: the slowest | A join, a booking or a payment: the slowest |
|---|---|---|---|
| Within half a minute | 1, and more once Google adds them | 4 seconds | 9 seconds |
| **Within half a minute** | **3 ready** | **0.7 seconds, with 500 coaches** | **4 seconds** |
| Within two minutes | 1 | 4 seconds | 9 seconds |
| In the same second | 3 ready | 3 seconds | 10 seconds |

A payment waits for Airwallex, so it takes some seconds with any number of servers. In every case nothing failed: 5 joined the class of 5, and each of the 8 paid once.

**Why Google doesn't do it by itself in time.** It adds a server when the servers it has are about 60% busy, counted over a minute, and the new one needs some seconds to start (10 in this
try, a guess). A crowd that a message brings has come and gone by then. Google's words, read through a search and not on the page itself: it looks at the processor "over a 1-minute period", and a
request that finds no room waits "for up to 3.5 times average startup time of container instances of this service, or 10 seconds, whichever is greater", then fails with a 429
([adding servers](https://docs.cloud.google.com/run/docs/about-instance-autoscaling), [waiting](https://docs.cloud.google.com/run/docs/container-contract)).

**Two things that were tried and left as they are:**

- **Fewer requests for each server** (`--concurrency` 40 or 25 in place of 80), so that a second one comes sooner. It came at about the same moment and nobody waited less. And an open chat takes one of
  those places for as long as it is open: with 40 chats on the only server, a limit of 40 kept everybody else out until the next server was there, and half of the visitors waited 12 seconds for Find a coach in place of 2.
  Four servers have room for 320 open chats and pages at 80, for 100 at 25.
- **Thruster**, Rails' own small front door, which hands out style and script files without the app. It is in the image. With one server those files came in at most 0.3 seconds in place of 2.5; the pages
  themselves were no quicker. With three servers ready it made no difference, so it isn't worth a new part before the opening. If it is wanted later, it
  needs `--args=./bin/thrust,./bin/rails,server --port 8080` and four things more:
  - `HTTP_PORT=8080`, the port Google asks at.
  - `--startup-probe=httpGet.path=/up,httpGet.port=8080,periodSeconds=2,failureThreshold=60` (not tried on Google). Thruster answers with an error until Rails is up, and without this check Google would send people by then.
  - `HTTP_WRITE_TIMEOUT=0`. Otherwise it cuts every answer that takes over 30 seconds.
  - `LOG_REQUESTS=0`. Otherwise it writes whole addresses in the log, with the codes that HiCoach keeps out of it.

  Live chats, a visitor's own address, the 2 MB limit and a payment under way when a server stops all worked with it.

## Making everybody update the app

**App versions** in the admin panel does it, with one box for iPhones and one for Android phones: `joshua-steps.md`, K (2 minutes).

| When | What to do |
|---|---|
| A normal new version | Nothing. Phones that update by themselves follow over days, and the server goes on answering the older app |
| A part doesn't work in the older app, but there is a way round it | **The line on top of the app** says so. Nobody is stopped |
| The older app does harm (a wrong amount, a lost message), or Claude says the server can't answer it any more | Raise **Oldest version allowed** in each box |

Raise it only once the new version is in that store **for everyone**. Before that, people are told to get a version they can't. Clearing the box undoes it.
It works only for v2's own versions, not for the old app.

## Going back to the version before

**The site broke after a release (5 minutes).** GitHub → **Actions → Live**: open the last good run and copy the version from its
summary (40 letters and numbers). Then **Run workflow**, type `RELEASE LIVE`, paste it in **Which version**, and leave the jobs `as they are`. The server and
the jobs both go back. Choose `on` only if the summary of the red run says **THE JOBS ARE OFF**: where they are off on purpose, `on` starts charging cards and sending emails.

**Faster, web pages only:** `https://console.cloud.google.com` → **Cloud Run → hicoach-live-web → Revisions**, the three dots beside the one
before → **Manage traffic → 100%** **(not checked)**. Do the full way after: the jobs still run the new version until then.

**What doesn't go back:** the database. A change that adds something does no harm to the older version. One that removes or renames
something can, so Claude says so in the pull request, and that one is released in two parts.

**The apps don't go back either.** After cutover night, tick **Publish coach.hicoach.app** too, and never go back past the version the app in the stores was built
from: `releases.md`, "Going back to an older server".

**How far back.** One release, and never further than the version of the opening night (`bad-days.md`, "A release goes wrong"). A version can also start to
keep something the one before can't read. Claude's pull request then says so, and it is named on that page. Leave the new version
running, tell Claude what is wrong, and release a fix. If you did go back, release the newer version again: lessons that waited are then charged.

**Data was damaged, not the site.** Tell Claude first. The steps, and what they cost, are in `bad-days.md`, "The data is gone or wrong". Everything written
after the time you go back to is lost, and Airwallex keeps what it took, so it is the last thing to try and never done alone.

## Taking it away again

**Only before hicoach.app has moved (step 5).** If it has, first put GoDaddy's records back as in your picture and wait an hour.

```sh
bash live.sh take-away
```

It refuses while hicoach.app points here, because after the night this would delete the real HiCoach. Otherwise it asks you to type `DELETE HICOACH LIVE`, then
deletes the database, the project with everything in it, and what it was allowed in `hicoach-app`. By hand after that: the records at GoDaddy, the variable `LIVE_RELEASER`, what
step 3 added at Google and Apple, and the webhook at Airwallex.

Costs stop the same day. Google keeps a deleted project's name for 30 days, so making it again sooner means bringing the old one back
(`gcloud projects undelete hicoach-live`), without its database **(not checked)**.

## The reasons, and the lists behind it

Nothing from here on needs doing. It is for Claude, and for when you wonder why.

## What is made

| Part | What it is | Size to start with | US$ a month |
|---|---|---|---|
| Web server | Cloud Run service `hicoach-live-web`: the app's API, the student pages, the admin panel | 1 processor and 1 GB each; 1 always on, up to 4 when busy | 13 when quiet, up to 70 for one that is busy all day; the extra ones only while they run |
| Jobs worker | Cloud Run worker pool `hicoach-live-jobs`: charges, holds, payouts, notices, calendars | 1, always on, 1 processor and 2 GB | 36 |
| Database | Cloud SQL `hicoach-live`, PostgreSQL 17 | 1 processor of its own, 3.75 GB of memory, 20 GB of disk that grows by itself | 53 at Google's Iowa price. **Singapore: not checked**, and dearer |
| Backups | Daily, kept 14 days, and a way back to any second of the last 7 days | | Under 10 (a guess: it grows with the data) |
| Front door | A Google load balancer with two fixed addresses and one certificate | 4 rules. Google asks the same for 1 to 5, and nothing for an address that a rule uses (its price pages, read 24 Dec 2026) | 18, plus about 2 US cents for each GB |
| Files | Cloud Storage bucket `hicoach-live-media`: photos, videos, chat files | | 2 US cents for each GB kept, 12 for each GB looked at |
| IDs | Cloud Storage bucket `hicoach-live-ids`: the pictures of coaches' IDs, until staff have checked them | | Next to nothing |
| Keys | Secret Manager | 15 to 20 | About 1 |
| Watching | Uptime checks, alerts and logs | 6 alerts | Under 2 |
| Email | Amazon SES, already set up for the test site | | Not checked |
| Push | Firebase, already set up | | 0 |

Where the prices come from: Google's pages for
[Cloud Run](https://cloud.google.com/run/pricing), [Cloud SQL](https://cloud.google.com/sql/pricing),
[load balancing](https://cloud.google.com/vpc/network-pricing), [storage](https://cloud.google.com/storage/pricing),
[Secret Manager](https://cloud.google.com/secret-manager/pricing) and
[monitoring](https://cloud.google.com/stackdriver/pricing), read on 23 Dec 2026, for a month of 730 hours, before the free
amounts. The pages show Claude one price and not Singapore's own. For Cloud Run, Singapore was about 20% more on 11 Dec
(`staging.md`). To see the exact figure: `https://cloud.google.com/products/calculator`, region **Singapore**.
A chat kept open counts as a request that never ends, so long open chats keep a web server at its busy price instead of its
quiet one. That is a reading of Google's price page, not measured.

### Why a project of its own

The test site is in the project `hicoach-app`. The live server goes in a new one, `hicoach-live`, because:

- the test site's account may reach **every** database in its project (`roles/cloudsql.client`), and GitHub's test deploy
  may change every Cloud Run service in it. In a separate project neither can touch live data by mistake;
- the bill, the logs and the alerts are the live site's only;
- it costs nothing extra: Google charges for the parts, not for the project.

These stay in `hicoach-app`, because the store apps and Google's approval are tied to it: Firebase (push, the website,
coach.hicoach.app), the Google sign-in client and the Google Calendar client.

### Why a load balancer

One address, hicoach.app, has to serve two things: the website (Firebase Hosting) and the student pages (the server),
including each coach's own page such as hicoach.app/daniel-reyes. `website/README.md` planned to let Firebase pass the
student pages on. Reading the code, that would break them:

- Firebase passes on only one cookie, named `__session`. The student pages keep the sign-in in another, so nobody
  could stay signed in. The count of visitors for a coach's Stats has a second one, which would be lost.
- Firebase gives up on a request after 60 seconds, and an open chat is one long request. Whether it carries
  live connections at all isn't checked. Nor is whether it can pass pages on to Singapore: no page Claude could read lists it.
- The server would see Firebase's address for every visitor. The limits on sign-in tries count by address.

The load balancer passes everything through unchanged. The website stays on Firebase and is published as today.

### Why two addresses

Phone networks put many people behind one IPv4 address, and HiCoach counts sign-in tries by address. By IPv6 each phone has numbers of its own (HiCoach counts the first half of the address, the /64). So the
front door has one of each, and each name at GoDaddy has two records: **A** for IPv4 and **AAAA** for IPv6.

- **The server has to know both.** `LOAD_BALANCER_IPS` holds the two with a comma between them, the second as `/64`: Google's help says the front door may use any address of that range. If the
  second were missing, everybody who comes by IPv6 would count as one person and be shut out together. `check` is red then.
- **The certificate doesn't wait for them.** Google checks HiCoach's names by the four CNAME records, so a missing or wrong AAAA record doesn't stop it (from extracts of its help; the pages don't open
  from Claude's machine). A wrong one does harm to people: their phones go to the wrong place. A missing one does none: they come by IPv4.
- **So the order is:** the front door, then the first release, which tells the server both, then the AAAA records.

**Don't follow `website/README.md`'s part about rewrites** (the lines about `firebase.json` under "When the backend is on Cloud Run"); it is older than this page. Followed, it would sign everybody out of the student pages.

| Address | Goes to | Changes when |
|---|---|---|
| `api.hicoach.app` | The server: the phone apps, coach.hicoach.app, Airwallex's messages | Step 2, new address |
| `admin.hicoach.app` | The server: the admin panel | Step 2, new address |
| `hicoach.app`, the website's own pages (`/`, `/about`, `/roadmap`, `/investors`, `/support`, `/privacy`, `/terms`, `/get`, `/sign-in`), its pictures and styles, and the two files that let links open the app | Firebase, as today | Step 5 |
| `hicoach.app/explore`, "Find a coach" | Firebase, which says "page isn't here". The server from the night on | Step 10 of the night |
| `hicoach.app`, everything else: `/home`, `/account`, lesson and package links, chats, coaches' own pages | The server | Step 5 |
| `www.hicoach.app` | Sends people to `hicoach.app` | Step 5 |
| `coach.hicoach.app` | Firebase. Today it is the test site's app | After the go on the night (`cutover.md`, step 10) |

A new page or folder on the website has to be added to the load balancer's list as well (`WEBSITE_PATHS` in the script), or the server answers "not found". A test
fails until it is. The website's own pictures and the server's styles both live under `/assets/`. They don't clash today.

The list also has the website's pages with a slash at the end (`/about/`): Firebase sends people on from there today, and the server would answer "not found". And it has
`/apple-app-site-association` and `/__/*`, which Firebase answers today. Nothing known uses those two, and they weren't tried through the front door.

## What must differ from the test site

| | Test site | Live |
|---|---|---|
| Sample people | Daniel, Lisa and the others | None. `HICOACH_STAGING` and `SAMPLE_COACH_PASSWORD` are never set, and without the first the sample week refuses to load |
| The rehearsal's replacing of emails and phone numbers | The rehearsal site only | None. `HICOACH_REHEARSAL_DATABASE` and `V1_KEEP_EMAILS` are never set: with the first set, the import would replace every real person's email address |
| The sign-in of the copy with the old app's data | The rehearsal site only | None. `REHEARSAL_SIGN_IN_CODE` is never set. By itself it opens nothing: the page also needs the rehearsal's own database (`backend/app/services/rehearsal_site.rb`) |
| "Test" banner | There isn't one in the code | Nothing to remove. Crash reports are marked "production" by themselves |
| Payments | Airwallex's sandbox, and test cards from the US | The real account: `AIRWALLEX_LIVE=1`. `AIRWALLEX_TEST_CARD_COUNTRIES` is not set (and is ignored with the live keys) |
| When nobody uses it | Switches off | One web server always on, and the jobs worker always on |
| Web servers | 1 at most | 1 to 4 |
| Jobs | Inside the web server | On their own worker. `SOLID_QUEUE_IN_PUMA` is not set |
| Admin panel | `/admin` on the test address | `admin.hicoach.app`, with nothing after it (`ADMIN_HOST`) |
| Direct address (`….run.app`) | Open | Closed: only the load balancer reaches the server |
| Release | By itself after each merge | By hand, by you only |

### Is the code safe with more than one web server?

Claude read the code for this on 23 Dec 2026, and measured two and four web servers of the live size with made-up people on its own machine (#983). Google Cloud's own machines weren't measured.

| What | With several servers |
|---|---|
| Sign-in tries, codes and page limits | Safe: counted in the database, not in one server's memory |
| Open chats | Safe: messages between servers go through the database |
| Photos and files | Safe: they go straight to the bucket. Nothing is kept on a server |
| Timed jobs | Safe: the database lets each run be queued once, even while an old and a new worker overlap for a moment |
| **Starting after a database change** | **Not safe by itself.** Each server prepares the database when it starts. Claude tried two at once: the second stops with an error. The live workflow prepares the database once, before any server starts |
| **Whose address a visitor has** | **Not safe by itself.** Behind a load balancer every visitor would count as one, and the limits would shut everybody out together. Fixed by the setting `LOAD_BALANCER_IPS` (pull request #840) |
| Connections to the database | A web server answers 12 people at a time and opens up to 15 connections: 12 for the app's own data, and 1 each for the cache, the jobs' queue and the chats (pull request #983). The sum is below |

**The sum of the connections.** 4 web servers at 15 are 60, and the jobs worker opens about 28: 88. While a release changes them the old and the new ones run side by side: 176 at the
most, and fewer since the old jobs stop first. The database allows **200**, and PostgreSQL keeps 3 of those for its owner. Measured on 23 Dec 2026 with a release in the middle at full load: 158 open, none refused. The alert is at 185,
which even a busy release doesn't reach. Leave `JOB_CONCURRENCY` and `RAILS_MAX_THREADS` unset: the first starts a second set of jobs that isn't in this sum, and the second raises the 12.
A test does the sum again when a setting in the code changes (`backend/test/config/connections_test.rb`, in #983).

**What the database writes in its log.** PostgreSQL's usual log quotes a row it refused, with the person's email, phone number and scrambled password. Two settings stop that:
`log_error_verbosity=terse` and `log_min_error_statement=panic`. Google's list of settings has both, with these values, and neither needs a restart (read through a search on 23 Dec 2026, not opened).

Jobs worker: **exactly one**. None, and no lesson is charged and no notice goes out. More than one isn't needed: this one does 10 jobs at a time.

## Every setting and key

A test compares this page with every setting the code reads (`backend/test/deploy/live_setup_test.rb`), and fails when one isn't named here. A live server with a
needed one missing doesn't start, and says which ("What may go wrong").

**Keys, in Secret Manager of `hicoach-live`.** "Made" means the script makes it and nobody ever sees it.

| Name in Secret Manager | The setting it fills | Where its value comes from |
|---|---|---|
| `live-database-password` | `HICOACH_DATABASE_PASSWORD` | Made |
| `live-secret-key-base` | `SECRET_KEY_BASE` | Made |
| `live-devise-jwt-secret-key` | `DEVISE_JWT_SECRET_KEY` | Made |
| `live-ar-primary-key`, `live-ar-deterministic-key`, `live-ar-key-derivation-salt` | `ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY`, `ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY`, `ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT` | Made. **Never change or delete these three**: without them nobody's calendar connection can be read, and HiCoach can't end Sign in with Apple for somebody who closes their account. Bank details aren't here: Airwallex keeps them |
| `live-google-maps-api-key` | `GOOGLE_MAPS_API_KEY` | Made: a new key, only for place search and travel distance |
| `live-airwallex-client-id`, `live-airwallex-api-key` | `AIRWALLEX_CLIENT_ID`, `AIRWALLEX_API_KEY` | You: the real Airwallex account. `joshua-steps.md`, U, has the six boxes to tick |
| `live-airwallex-webhook-secret` | `AIRWALLEX_WEBHOOK_SECRET` | You: the real account's webhook (step 1). Until then a made-up one stands in, so that the server can start; the jobs can't go on with it |
| `live-smtp-address`, `live-smtp-username`, `live-smtp-password` | `SMTP_ADDRESS`, `SMTP_USERNAME`, `SMTP_PASSWORD` | Copied from the test site's (`staging.md`, step 10). If it has none, the script asks you. Both sites send as hicoach.app from one Amazon account, so a second login would protect nothing more |
| `live-review-coach-password`, `live-review-student-password` | `REVIEW_COACH_PASSWORD`, `REVIEW_STUDENT_PASSWORD` | Made. You read them in Secret Manager for the stores' forms (`joshua-steps.md`, O, item 3) |
| `live-google-calendar-client-id`, `live-google-calendar-client-secret` | `GOOGLE_CALENDAR_CLIENT_ID`, `GOOGLE_CALENDAR_CLIENT_SECRET` | You: "Google Calendar", above. Can wait |
| `live-apple-team-id`, `live-apple-sign-in-key-id`, `live-apple-sign-in-key` | `APPLE_TEAM_ID`, `APPLE_SIGN_IN_KEY_ID`, `APPLE_SIGN_IN_KEY` | Copied from the test site's (`joshua-steps.md`, P). Can wait |
| `live-blocked-words` | `BLOCKED_WORDS` | You: the list of offensive words you approved, one on each line (step 6). **Needed before the apps are sent for review**: without it the filter checks nothing. It never goes in this repository, which is public |
| `live-v1-database-url` | `V1_DATABASE_URL` | Cutover night only, then deleted ("The night") |

`DATA_GOV_SG_API_KEY` (the weather) is optional and left out: the weather service answers without a key.

**Settings that aren't secret**, fixed in the workflow or taken from GitHub's variables. Where the test site has the right value already, the workflow uses its `STAGING_`
variable, and a `LIVE_` one of the same name replaces it.

| Setting | Live value |
|---|---|
| `DATABASE_HOST` | `/cloudsql/hicoach-live:asia-southeast1:hicoach-live` |
| `WEB_BASE_URL` | `https://hicoach.app` |
| `ADMIN_HOST` | `admin.hicoach.app` |
| `CORS_ORIGINS` | `https://coach.hicoach.app,https://hicoach-coach.web.app` |
| `LOAD_BALANCER_IPS` | The front door's two fixed addresses, the IPv6 one as a `/64`. The workflow looks them up |
| `AIRWALLEX_LIVE` | `1` |
| `AIRWALLEX_APPLE_PAY`, `AIRWALLEX_GOOGLE_PAY`, `AIRWALLEX_PAYNOW` | `0` until each is set up in the real account (step 6), then `1`: `LIVE_APPLE_PAY`, `LIVE_GOOGLE_PAY`, `LIVE_PAYNOW` |
| `MEDIA_BUCKET`, `MEDIA_SIGNER` | `hicoach-live-media`, and the server's own account |
| `ID_BUCKET` | `hicoach-live-ids`: the pictures of coaches' IDs, which Google doesn't keep for a while after they are deleted. Not the same as `MEDIA_BUCKET` |
| `FCM_PROJECT` | The test site's: the phone apps are built with it |
| `GOOGLE_CLIENT_IDS`, `GOOGLE_WEB_CLIENT_ID` | The test site's own: the phone apps sign in with that web client, so a new one would be refused |
| `APPLE_CLIENT_IDS`, `APPLE_WEB_CLIENT_ID` | The test site's: `com.app.hiCoach` and the Services ID; the Services ID |
| `REPORTS_EMAIL` | Left out: when a chat, a coach's profile or a review is reported, HiCoach emails hello@hicoach.app, at most every 15 minutes, with no names. **Somebody must read that mailbox every day.** For another address, or two with a comma between them: a GitHub **secret** named `LIVE_REPORTS_EMAIL`, made as in the next row |
| `SENTRY_DSN` | The same as the test site's, once the privacy policy says so (`joshua-steps.md`, N). In GitHub as a **secret**, never a variable, because the log is public: **Settings → Secrets and variables → Actions → Secrets → New repository secret**, name `LIVE_SENTRY_DSN` |

Left alone, because the code's own value is right: `COACH_APP_URL`, `EMAIL_FROM`, `SMTP_PORT`, `STAFF_GOOGLE_DOMAIN`,
`RAILS_LOG_LEVEL`, `RAILS_MAX_THREADS`, `JOB_CONCURRENCY`, `WEB_CONCURRENCY`, `PIDFILE`, `BUNDLE_GEMFILE`. The jobs worker sets `JOBS_WORKER` for itself, and the web server `WEB_SERVER`. Google sets `PORT` and `K_REVISION`.

Used by one command only, never by the server: `EMAIL` (`live.sh staff`); `BACK_TO` (`live.sh lost-hours`); `WRITE`, `MONEY_ROWS`, `PEOPLE`, `SETTLED`, `V1_CARDS_LIST`, `V1_FILES_DIR`, `V1_STATEMENTS_DIR`, `V1_TEST_ACCOUNTS` and
`DISABLE_DATABASE_ENVIRONMENT_CHECK` (the import and the emptying); `ONLY_IF_MISSING` (the test site's sample week).

## Where the test site's address could still reach real people

Every place in the code and settings that holds it, looked for on 23 Dec 2026, with the step that changes it.

| Where | Today | Changes in |
|---|---|---|
| The website: "Student or parent", in the menu of every page and on `/sign-in` | The test site | The night, "Step 10, the website's sign-in" |
| The website: "Coach", and anybody who opens coach.hicoach.app | coach.hicoach.app, which is the test site's app | The night, "Step 10, coach.hicoach.app", after the test app has its own address |
| The phone apps | Built in by Codemagic: `API_BASE_URL` and `APPLE_REDIRECT_URI`, in the group `hicoach_app_config` | Step 6, before the build for the stores. A build made earlier keeps the test site for good, so never send one of those to the stores. Every later test build then uses the live server too |
| Links in emails, notices and lesson links | The live server writes `https://hicoach.app` | The release workflow sets it (`WEB_BASE_URL`), and `check` is red when it is anything else |
| Back from Google Calendar in the coach app | `https://coach.hicoach.app`, the code's own value | Right after the night. Before it, a coach who connects Google on the live server lands in the test site's app |
| Airwallex's messages | Two accounts, the sandbox and the real one, each with its own webhook | Step 1 or 4 |
| Sign in with Google and Apple | Both sites' addresses are on the list | Step 3. The test site's may stay |

The code of the phone apps and of the server holds no address of the test site.

## How it can be both full and empty

The reviewers need people and lessons on the live server before the stores approve. The import needs it empty. Both are true
because they are at different times:

1. For the reviews the server holds only Coach Sample and Student Sample, the staff list, one real coach, whoever helped with a try, and anything the reviewers did.
2. **Don't fix the night's date until both stores have approved**, with the release held. After that no reviewer needs to sign in.
3. The night starts by switching the jobs off and emptying the server. The import then runs into an empty one.
4. After the import and its check, `reviewers:reset` makes the two sign-ins again, for the next review.

**A stranger could sign up in between.** From step 5 the student pages are open at hicoach.app. "Find a coach" stays closed (question 6), but anyone who types
`/home`, or has a coach's own address, can join with Google or Apple. The emptying would delete their account, and a card
payment of theirs would be real money. So the emptying names them first and refuses until they are dealt with.

**The emptying also clears what staff typed**: the staff list, a changed fee, promo codes, banners and the oldest app version.
Put those in after the import, not before. The old app's 2 banners don't move either: add the ones you still want under **Banners**, which asks
for the picture, what it says and its dates.

## Not built yet

1. **coach.hicoach.app.** The test site publishes there after every merge. Before the live app goes there, the test app needs an address of its
   own, or the next merge puts it back in front of real coaches. It is built and waits for you: `staging.md`, step 2, "An address of its own".
2. **The release workflow.** It is a draft in `docs/deploy/live-workflow.yml`, outside `.github/workflows/`, so it can't run. Claude moves it after step 3.
3. **One dress rehearsal of the night's commands** on the empty live server, before the real one (`cutover.md`, "The rehearsal, in clicks").

**Who can release.** The draft's first lines say how it is guarded. GitHub's own approval button ("Required reviewers") isn't used: it stops working on a private repository on
our plan. The guard stops a slip and another person's press. It doesn't stop somebody who can change `main`, because the check is in a file on `main`. So `main` needs a rule that
changes come by pull request (**Settings → Rules**), which on a private repository needs a paid plan **(not checked)**.

## How this was checked

On Claude's machine, 23 Dec 2026:

- The script ran from start to end against a stand-in for Google Cloud, GoDaddy, Airwallex and Amazon (`backend/test/support/fake_cloud`). It was stopped at every step in turn, before
  and after Google did the work, and started again each time: nothing was made twice and no key was replaced.
- No key showed in what it prints. The database's password is the one that goes on a command line, and gcloud's own log is off.
- Every command and option was read by Google's own command-line tool, which checks the words and not whether Google accepts them.

**Only a real try can show:** whether Google accepts all of it together; whether visitors by IPv6 are each seen as themselves (`check` looks for the opposite in the last hour's log); whether the front door can be made before the web server; how long the certificate takes; whether Airwallex takes a webhook
for an address that doesn't answer; which of its two names GitHub gives this repository (both are let in); whether the two files that let links open the app come through
the front door (`check` looks); and Singapore's prices.
