# What nobody has seen the real one do yet (26 Dec 2026)

For Joshua. HiCoach leans on other companies: Airwallex, Amazon, Apple, Google, GitHub, Codemagic and WhatsApp. Tests and stand-ins cover each of them. This page
lists what has never been seen with the real one, the worst first. **It gives no order and no steps of its own:** the order is the table at the top of
[joshua-steps.md](joshua-steps.md) ("row 3" is a row there), and the steps are behind each link. Only the two at the end were written nowhere else.

**What stands between you and the opening, in five lines**

1. **Other companies' answers.** Airwallex's approval and its written yes (rows 1 and 2), Amazon's yes to emails for everybody (row 3), Google on Android (row 5), and the stores' reviews (row 20). The saved cards take longest, about 4 weeks, but the night can go without them.
2. **About 2 hours at a computer** for tries that need nothing first: rows 3, 7, 10 and 11, and "Ten minutes" below.
3. **About 1 hour with two phones** (row 12). No try of the new app on a real phone is written down.
4. **The live server, which isn't made yet** (rows 15 to 18). Most of what is unknown about Google's servers can only be seen there.
5. **Whoever runs the old app**, who has to say how it is stopped and opened again (row 6).

## The list

| | What we count on | If it isn't so | Your time | Where the steps are |
|---|---|---|---|---|
| 1 | **Airwallex** charges, refunds and pays out once, and says so | A card is charged twice, or a coach is paid twice or not at all | 35 minutes, and 30 on another day. Then a real card and a real payout | Row 10: [airwallex-tries.md](airwallex-tries.md). Row 18 |
| 2 | **Amazon** sends HiCoach's emails to everybody, and **Apple** passes them on to hidden addresses | On the night, moved people who sign in with Google or Apple get no code, so they can't get in. This is a no-go | 25 minutes, and up to 4 days of waiting | Row 3 |
| 3 | **The old app** can be stopped at Amazon, and opened again | A no-go at 4 am leaves everybody without an app, nobody knows how long | A message now, an evening later | Row 6, then [S](joshua-steps.md#s-what-only-a-trial-can-answer-during-the-rehearsal-row-16-and-after-it-row-18), try 1 |
| 4 | **Google Cloud** makes the live server, takes a release, and runs the jobs. The scripts have only met a stand-in | No opening until it is mended. Nobody's data is at risk: nobody uses it yet | 2 hours, over rows 15 and 17 | [live.md](live.md), steps 1 to 7 |
| 5 | **HiCoach can go back to an earlier hour** when its data is damaged. The copy has steps. Moving HiCoach onto the copy had none | On the worst day, the way back is tried for the first time | 45 minutes, half of it waiting | "Going back an hour", below, in row 17 |
| 6 | **HiCoach can go back to the version before**, and the jobs go off and on | A bad release stays up, and cards may be charged wrongly meanwhile | 30 minutes | Row 18: S, tries 4 and 5 |
| 7 | **Phones let the new app land on the old one**, and it opens | Everybody who updates on the night is stuck. After the release there is no way back | 15 minutes, two phones | Row 12: [A](joshua-steps.md#a-a-test-build-on-your-phones-about-an-hour), "The try over the old app" |
| 8 | **Google** lets HiCoach be installed on Android, and both **stores** say yes | No night, or a night for iPhones only | 2 minutes, then 1 hour of forms. Up to 7 days of waiting, sometimes longer | Rows 5 and 20 |
| 9 | **Sign-in with Google and Apple** works on phones, in the browser, and for people from the old app | Those people can't get in. An account from the old app that signs in this way has no password to fall back on | 4 minutes on phones, 10 in the browser. A moved person only on the night | Row 12, try 6. Row 8. [cutover.md](cutover.md), step 9 |
| 10 | **Google's sign-in lets your staff into the admin panel** | Nobody can approve a payout or decide a disagreement | 2 minutes | "Ten minutes", below |
| 11 | **Notices reach a locked phone** (Firebase, Apple, Google) | A coach misses a request. The urgent ones go by email too | 11 minutes, then once more on the live server, where another program sends them | Row 12, tries 2 and 3. `live.md`, step 6, item 3 |
| 12 | **The phone's card form** and the bank's page inside the app | Nobody can add a card in the app. hicoach.app in a browser is the way round | 6 minutes | Row 12, try 4 |
| 13 | **"Update HiCoach"** stops an old version of the app | A version with a bad fault can't be called back | Can't be tried before a second version is in the stores. Try it with that one | [K](joshua-steps.md#k-making-old-versions-of-the-app-update-2-minutes-only-when-an-old-version-must-stop-working) |
| 14 | **You hear when something breaks**: Google's alerts, the log, Sentry | A fault goes on until somebody complains | 5 minutes, and 20 for Sentry | `live.md`, step 7. Row 13. The log: "Ten minutes", below |
| 15 | **A coach's own calendar** blocks their hours (Google, and Apple's on the iPhone) | A coach is booked over a dentist's appointment | 20 minutes for Google, 4 for Apple | Row 11. Row 12, try 7 |
| 16 | **A hicoach.app link opens the app** | It opens the browser instead. Everything still works there | 5 minutes, then 2 on the phones | Row 7. Row 12, try 5 |
| 17 | **Google Maps** finds a place and opens it on a phone | The place is typed by hand, and a distance charge may be missing | 3 minutes | "Ten minutes", below |
| 18 | **WhatsApp** opens with the message ready | The coach copies the text by hand | 2 minutes | "Ten minutes", below |
| 19 | **Apple ends a sign-in** when an account closes | Apple can hold the app back in its review | 15 minutes | Row 14 |
| 20 | **The weather office (NEA)** says rain in words HiCoach knows | A lesson card shows no rain. Coaches can report rain all the same | None. On a rainy day, send Claude a picture of a lesson card in the coach app | |

**Seen already, so not in the list:** Codemagic builds both apps and hands them to Apple and Google (24 Dec). The test site takes a new version with each merge.
A photo is stored and shown there (16 Dec). A card is saved and held there. NEA answers there on a dry day (12 Dec). Build 28 is for the test site: a build for the
live one comes in row 17.

**Set up on the test site, as its release of 26 Dec shows:** Airwallex with its messages, Apple Pay, Google Pay and PayNow, email, notices, photos, Google Maps, and sign-in with Google and Apple.
**Not set up there yet:** Google Calendar (row 11), Sentry (row 13) and Apple's key for closed accounts (row 14).

## What Claude can do by itself

Most of the list needs your sign-in or a phone, and Claude has neither. It can do this much:

- **16, half of it: done on 26 Dec.** hicoach.app's two lists of apps answer. Apple's names the team `H7T2T5LPHY`, and Google's starts with `CF:58:FF:CA`. Row 7 is the other half: are those
  your values?
- **8, and the build for the live server:** start a build at Codemagic, read what went wrong, and put in values that aren't secret. Only when you say so.
- **15:** if you ask for it, and your Google Calendar is connected to Claude, look there whether Daniel's lesson arrived.
- **20:** compare NEA's words with HiCoach's, once you let Claude's machine reach `api-open.data.gov.sg`. It is refused today. Say "let Claude reach NEA", and press Allow.
- **1 to 7:** read what a paste printed, mend what is wrong, and write down the times.

## Ten minutes on the test site (any day)

**Start here:** on a computer, open <https://hicoach-backend-staging-139369729295.asia-southeast1.run.app/admin>. The names in Google's and WhatsApp's windows weren't checked.

- [ ] **1. Staff sign-in** (2 minutes). Sign in with your @hicoach.app Google account.
  - Good: the admin panel opens. **"... isn't on HiCoach's staff list" is good too:** Google's part worked, and only the list is empty. Nobody wrote down whether you are on the test site's.
    Then paste this in Cloud Shell, type your address, and sign in again. Any other sentence: send it to Claude.

    ```sh
    (
    read -r -p "Your @hicoach.app address: " who
    [[ $who =~ ^[A-Za-z0-9._+-]+@hicoach\.app$ ]] || { echo "That isn't an @hicoach.app address. Nothing was changed."; exit 1; }
    gcloud run jobs execute hicoach-staging-sample-week --project hicoach-app --region asia-southeast1 --wait \
      --args=admin:payout_approver --update-env-vars="EMAIL=$who" && echo "Done. Sign in again."
    )
    ```
- [ ] **2. A place** (3 minutes). Open <https://coach.hicoach.app> and sign in as `daniel@example.sg`, with the sample people's password. Under **Students**, press **New lesson** beside Lisa. Under **Place and court**, type `Kallang Tennis`.
  - Good: suggestions show while you type. Pick one, and save the lesson for a day next week. Open the lesson and press **Open in Google Maps**: it shows the same place.
  - Then cancel that lesson.
- [ ] **3. WhatsApp** (2 minutes, on your phone). Open <https://coach.hicoach.app> there, sign in as Daniel, open a class in **Schedule**, and press **Share the link**, then **WhatsApp**.
  - Good: WhatsApp opens and asks who to send it to, with the message already there. Send it to nobody, or to yourself. The button that opens one person's chat can't be tried here: the made-up
    people have no number, so that it never reaches a stranger.
- [ ] **4. The log** (3 minutes). [L](joshua-steps.md#l-reading-what-went-wrong-on-the-server-3-minutes-only-when-something-looks-wrong), with the project `hicoach-app`.
  - Good: lines that start with "Error report:", or none at all. An error from Google about your sign-in isn't good.

## Going back an hour, tried once (in row 17, 45 minutes)

It is a drill for [bad-days.md](bad-days.md), "The data is gone or wrong". It goes with `live.md`, step 8, which makes the copy anyway. **Do it before anybody but you and the coach
who helps uses the live server, and with no lesson of theirs that day.** The site is closed for about 20 minutes. The live database is never changed: HiCoach only looks
at the copy for a while. What somebody does while it looks at the copy is lost.

1. `bash live.sh restore-test` in Cloud Shell. Wait for "The copy runs, so the backup works."
2. Run **Live** on GitHub with **The jobs**: `off`. Wait for the green tick.
3. Close the site. This is step 2 of `bad-days.md`:

   ```sh
   gcloud run services update hicoach-live-web --project hicoach-live --region asia-southeast1 --ingress internal
   ```

   Good: <https://hicoach.app/home> shows an error page after a minute.
4. GitHub → **Settings → Secrets and variables → Actions → Variables → New repository variable**. Name `LIVE_CLOUD_SQL`, value `hicoach-live:asia-southeast1:hicoach-restore-test`.
   Then run **Live** again, jobs `off`. Good: green, and <https://hicoach.app/home> opens again.
5. `bash live.sh lost-hours`. For the time, type one hour before step 1, like `2027-01-05 14:05`.
   Good: the first line ends in `hicoach-restore-test`, and then a list or "Nothing is left". **Put nothing right:** the live database knows those payments.
6. **Back again.** Delete the variable `LIVE_CLOUD_SQL`, and run **Live** once more, jobs `off`. Then paste `bash live.sh lost-hours` again.
   Good: it stops with "HiCoach still uses the damaged database, hicoach-live". Here that is what you want: HiCoach is home.
7. `bash live.sh restore-done` deletes the copy. It refuses while HiCoach still uses it.
8. Run **Live** with the jobs `on`, if they were on before. `bash live.sh check` has no `RED`.

Send Claude the time each step took. **Stuck half way?** Steps 6 and 8 bring everything back. Tell Claude first if step 6 is red.

## How this was checked

Read in the pages named here, and in the code. The two web addresses in "What Claude can do" were opened on 26 Dec 2026. `restore-done`'s refusal was tried against a stand-in for Google
Cloud. **Not tried:** every step in the two lists above, on the real sites. The times are guesses, except those that come from another page.
