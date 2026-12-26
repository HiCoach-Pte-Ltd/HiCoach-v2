# What nobody has seen the real one do yet (26 Dec 2026)

For Joshua. HiCoach leans on other companies: Airwallex, Amazon, Apple, Google, GitHub, Codemagic and WhatsApp. Tests and stand-ins cover each of them. This page
lists what has never been seen with the real one, the worst first. **It gives no order and no steps of its own:** the order is the table at the top of
[joshua-steps.md](joshua-steps.md) ("row 3" is a row there), and the steps are behind each link. Only the two at the end were written nowhere else.

**What stands between you and the opening, in five lines**

1. **Other companies' answers.** Airwallex's approval and its written yes (rows 1 and 2), Amazon's yes to emails for everybody (row 3), Google on Android (row 5), and the stores' reviews (row 20). The saved cards take longest, about 4 weeks, but the night can go without them.
2. **About 2 hours at a computer** for tries that need nothing first: rows 3, 7, 10 and 11, and "Ten minutes" below.
3. **About 1 hour with two phones** (row 12), with [two-phones.md](two-phones.md) to tick off. No try of the new app on a real phone is written down.
4. **The live server, which isn't made yet** (rows 15 to 18). Most of what is unknown about Google's servers can only be seen there.
5. **Whoever runs the old app**, who has to say how it is stopped and opened again (row 6).

## The list

| | What we count on | If it isn't so | Your time | Where the steps are |
|---|---|---|---|---|
| 1 | **Airwallex** charges, refunds and pays out once, and says so | A card is charged twice, or a coach is paid twice or not at all | 35 minutes, and 30 on another day. Then a real card and a real payout | Row 10: [airwallex-tries.md](airwallex-tries.md). Row 18 |
| 2 | **Amazon** sends HiCoach's emails to everybody, and **Apple** passes them on to hidden addresses | On the night, moved people who sign in with Google or Apple get no code, so they can't get in. This is a no-go | 25 minutes, and up to 4 days of waiting | Row 3 |
| 3 | **The old app** can be stopped at Amazon, and opened again | A no-go at 4 am leaves everybody without an app, nobody knows how long | A message now, an evening later | Row 6, then [S](joshua-steps.md#s-what-only-a-trial-can-answer-during-the-rehearsal-row-16-and-after-it-row-18), try 1 |
| 4 | **Google Cloud** makes the live server, takes a release, and runs the jobs. The scripts have only met a stand-in | No opening until it is mended. Nobody's data is at risk: nobody uses it yet | 2 hours, over rows 15 and 17 | [live.md](live.md), steps 1 to 7 |
| 5 | **The night's commands** move the old app's data on Google Cloud. The import ran on a real copy once, the rest never there | No date for the night until they are mended. The old app is only copied | An evening, with Claude | Row 16: [cutover.md](cutover.md), "The rehearsal, in clicks" |
| 6 | **HiCoach can go back to an earlier hour** when its data is damaged. Making the copy has a try of its own, moving HiCoach onto it had none | On the worst day, the way back is tried for the first time | 45 minutes, half of it waiting | "Going back an hour", below, in row 17 |
| 7 | **HiCoach can go back to the version before**, and the jobs go off and on | A bad release stays up, and cards may be charged wrongly meanwhile | 30 minutes | Row 18: S, tries 4 and 5 |
| 8 | **Phones let the new app land on the old one**, and it opens | Everybody who updates on the night is stuck. After the release there is no way back | 15 minutes, two phones | Row 12: [two-phones.md](two-phones.md), try 1 |
| 9 | **Google** lets HiCoach be installed on Android, and both **stores** say yes | No night, or a night for iPhones only | 2 minutes, then 1 hour of forms. Up to 7 days of waiting, sometimes longer | Rows 5 and 20 |
| 10 | **Airwallex may charge the cards that move from the old app**, without the student there | Everybody who pays by card adds it again. The night can go on | 30 minutes, and about 4 weeks of waiting | Rows 1, 21 and 22 |
| 11 | **Sign-in with Google and Apple** works on phones, in the browser, and for people from the old app | Those people can't get in. An account from the old app that signs in this way has no password to fall back on | 5 minutes on phones, 10 in the browser. A moved person only on the night | Row 12, try 2. Row 8. [cutover.md](cutover.md), step 9 |
| 12 | **Google's sign-in lets your staff into the admin panel** | Nobody can approve a payout or decide a disagreement | 2 minutes | "Ten minutes", below |
| 13 | **Notices reach a locked phone** (Firebase, Apple, Google) | A coach misses a request. The urgent ones go by email too | 11 minutes, then once more on the live server, where another program sends them | Row 12, tries 3 and 5. `live.md`, step 6, item 3 |
| 14 | **The phone's card form** and the bank's page inside the app | Nobody can add a card in the app. hicoach.app in a browser is the way round | 5 minutes | Row 12, try 6 |
| 15 | **"Update HiCoach"** stops an old version of the app | A version with a bad fault can't be called back | Can't be tried before a second version is in the stores. Try it with that one | [K](joshua-steps.md#k-making-old-versions-of-the-app-update-2-minutes-only-when-an-old-version-must-stop-working) |
| 16 | **You hear when something breaks**: Google's alerts, the log, Sentry | A fault goes on until somebody complains | 5 minutes, and 20 for Sentry | `live.md`, step 7. Row 13. The log: "Ten minutes", below |
| 17 | **A coach's own calendar** blocks their hours (Google, and Apple's on the iPhone) | A coach is booked over a dentist's appointment | 20 minutes for Google, 5 for Apple | Row 11. Row 12, try 9 |
| 18 | **A hicoach.app link opens the app** | It opens the browser instead. Everything still works there | 5 minutes, then 2 on the phones | Row 7. Row 12, try 8 |
| 19 | **Google Maps** finds a place and opens it on a phone | The place is typed by hand, and a distance charge may be missing | 3 minutes | "Ten minutes", below |
| 20 | **WhatsApp** opens with the message ready | The coach copies the text by hand | 2 minutes | "Ten minutes", below |
| 21 | **Apple ends a sign-in** when an account closes | Apple can hold the app back in its review | 15 minutes | Row 14 |
| 22 | **A coach's link opened from Instagram** shows how to go on | A new student taps "Sign in" in Instagram's own small browser and can't make an account | 3 minutes | "Ten minutes", below, 5 |
| 23 | **The weather office (NEA)** says rain in words HiCoach knows | A lesson card shows no rain. Coaches can report rain all the same | None. On a rainy day, send Claude a picture of a lesson card in the coach app | |

**Seen already, so not in the list:** Codemagic builds both apps and hands them to Apple and Google (24 Dec). The test site takes a new version with each merge.
A photo is stored and shown there (16 Dec). A card is saved and held there. NEA answers there on a dry day (12 Dec). Build 28 is for the test site: a build for the
live one comes in row 17.

**Set up on the test site, as its release of 26 Dec shows:** Airwallex with its messages, Apple Pay, Google Pay and PayNow, email, notices, photos, Google Maps, and sign-in with Google and Apple.
**Not set up there yet:** Google Calendar (row 11), Sentry (row 13) and Apple's key for closed accounts (row 14).

## What Claude can do by itself

Most of the list needs your sign-in or a phone, and Claude has neither. It can do this much:

- **Links that open the app (18), half of it: done on 26 Dec.** hicoach.app's two lists of apps answer. Apple's names the team `H7T2T5LPHY`, and Google's starts with `CF:58:FF:CA`. Row 7 is the other half: are those
  your values?
- **The build for the stores (9):** start a build at Codemagic, read what went wrong, and put in values that aren't secret. Only when you say so.
- **Google Calendar (17):** if you ask for it, and your Google Calendar is connected to Claude, look there whether Daniel's lesson arrived.
- **Rain (23):** compare NEA's words with HiCoach's, once you let Claude's machine reach `api-open.data.gov.sg`. It is refused today. Say "let Claude reach NEA", and press Allow.
- **1 to 10:** read what a paste printed, mend what is wrong, and write down the times.

## Ten minutes on the test site (any day)

**Start here:** on a computer, open <https://hicoach-backend-staging-139369729295.asia-southeast1.run.app/admin>. The names in Google's and WhatsApp's windows weren't checked.

- [ ] **1. Staff sign-in** (2 minutes). Sign in with your @hicoach.app Google account.
  - Good: the admin panel opens. **"... isn't on HiCoach's staff list" is good too:** Google's part worked, and only the list is empty. Nobody wrote down whether you are on the test site's.
    Then paste this in Cloud Shell. It shows who is on the list, asks for the address to add, and asks once more before it adds it. It only knows the test site. After that, sign in again.

    ```sh
    curl -fsSL https://raw.githubusercontent.com/HiCoach-Pte-Ltd/HiCoach-v2/main/deploy/staging/staff.sh -o staff.sh && bash staff.sh
    ```

    Any other sentence: send it to Claude.
- [ ] **2. A place** (3 minutes). Open <https://coach.hicoach.app> and sign in as `daniel@example.sg`, with the sample people's password. Under **Students**, press **New lesson** beside Chloe ("Lisa Moh pays"). Under **Place and court**, type `Kallang Tennis` in the box **Place**.
  - Good: suggestions show while you type. Pick one, and press **Send lesson link**. It opens a page with ways to send it: press **Done**. On the lesson, press **Open in Google Maps**: it shows the same place.
  - Leave that lesson for try 3.
- [ ] **3. WhatsApp** (2 minutes, on your phone). Open <https://coach.hicoach.app> there, sign in as Daniel, open the lesson of try 2 in **Schedule** (it says "Not accepted yet"), and press **Share the link again**, then **WhatsApp**.
  - Good: WhatsApp opens and asks who to send it to, with the message already there ("Hi Lisa, here's Chloe's next lesson with me: ..."). Send it to nobody. The button that opens one person's chat can't be tried here: the made-up
    people have no number, so that it never reaches a stranger.
  - Then take the lesson back: **Done**, **Cancel**, **Cancel lesson link**.
- [ ] **4. The log** (3 minutes). [L](joshua-steps.md#l-reading-what-went-wrong-on-the-server-3-minutes-only-when-something-looks-wrong), with the project `hicoach-app`.
  - Good: lines that start with "Error report:", or none at all. An error from Google about your sign-in isn't good.
- [ ] **5. A coach's link in Instagram** (3 minutes more, on your phone). In Instagram, send yourself this in a message, then tap it there:
  `https://hicoach-backend-staging-139369729295.asia-southeast1.run.app/daniel-reyes`. On the page, press **Sign in to book**.
  - Good: there is no Google or Apple button. It says that this doesn't work inside another app, and how to open the page in Safari (Chrome on Android). Do what it says: the same page opens
    there, with both buttons, and Google signs you in. The first time, it asks you to tick "I'm 18 or over".
  - **Send Claude a picture of Instagram's menu**, and say whether **Copy link** worked. If Google's button does show inside Instagram, send a picture of that too. Facebook, TikTok, Telegram, LINE and WeChat
    are the same try. Nobody has seen any of them.

## Going back an hour, tried once (in row 17, 45 minutes)

It is a drill for [bad-days.md](bad-days.md), "The data is gone or wrong". It goes with `live.md`, step 8, which makes the copy anyway. **Do it before anybody but you and the coach
who helps uses the live server, and with no lesson of theirs that day.** The site is closed for about 20 minutes. The live database is never changed: HiCoach only looks
at the copy for a while. What somebody does while it looks at the copy is lost.

**Each time it says "run Live":** GitHub → **Actions → Live → Run workflow**. Type `RELEASE LIVE` in the first box, leave **Which version** empty, choose **The jobs** as the step says, press
**Run workflow** and wait for the green tick. Without the two words nothing runs. **Emails come meanwhile** that the site is down and the jobs have stopped: that is right, it is the alerts of
`live.md`, step 7.

1. In Cloud Shell get the newest script, because an older one can delete a copy that is in use. Then make the copy, and **write down the time you start**:

   ```sh
   curl -fsSL https://raw.githubusercontent.com/HiCoach-Pte-Ltd/HiCoach-v2/main/deploy/live/setup.sh -o live.sh && bash live.sh restore-test
   ```

   It says 404? The repository is private by now: `live.md`, step 1, says how to get it then, and after it paste `bash live.sh restore-test`. Wait for "The copy runs, so the backup works."
2. Run **Live**, jobs `off`.
3. Close the site. This is step 2 of `bad-days.md`:

   ```sh
   gcloud run services update hicoach-live-web --project hicoach-live --region asia-southeast1 --ingress internal
   ```

   Good: <https://hicoach.app/home> shows an error page after a minute.
4. GitHub → **Settings → Secrets and variables → Actions → Variables → New repository variable**. Name `LIVE_CLOUD_SQL`, value `hicoach-live:asia-southeast1:hicoach-restore-test`.
   Then run **Live**, jobs `off`. Good: green, and <https://hicoach.app/home> opens again.
5. `bash live.sh lost-hours`. For the time, type one hour before the time you wrote down, like `2027-01-05 14:05`.
   Good: the first line ends in `hicoach-restore-test`, and then a list or "Nothing is left". **Put nothing right:** the live database knows those payments.
6. **Back again.** Delete the variable `LIVE_CLOUD_SQL`, and run **Live**, jobs `off`. **Red? Stop, and tell Claude: don't do step 7 or 8.** Green: paste `bash live.sh lost-hours` again.
   Good: it stops with "HiCoach still uses the damaged database, hicoach-live". Here that is what you want: HiCoach is home.
7. `bash live.sh restore-done` deletes the copy. It refuses while HiCoach still uses it.
8. **Not before step 6 is green:** run **Live**, jobs `on`, if they were on before. `bash live.sh check` has no `RED`.

Send Claude the time each step took. **Stuck half way?** Steps 6 and 8 bring everything back.

## How this was checked

Read in the pages named here, and in the code. The two web addresses in "What Claude can do" were opened on 26 Dec 2026. `restore-done`'s refusal was tried against a stand-in for Google
Cloud. "Ten minutes", 2, 3 and 5, was pressed in a browser on Claude's machine on 26 Dec, with
stand-ins for Google and a browser that calls itself Instagram. **Not tried:** every step in the two lists above, on the real sites. The times are guesses, except those that come from another page.
