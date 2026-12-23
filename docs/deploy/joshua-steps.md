# What only Joshua can do, in the shortest order (16 Dec 2026, brought up to date 23 Dec 2026)

Claude can't sign in to Google Cloud, Firebase, Apple's developer account, App Store Connect or Airwallex, so
these steps are Joshua's. Everything else on the roadmap's "Things only Joshua can do" list is either done or
handed to Claude. Since 16 Dec 2026, Claude can use Codemagic itself (a Codemagic API token is saved in the
Default cloud environment): it fills the `hicoach_app_config` group, starts test builds and reads their logs.
Only a session that runs in the Default environment has that token.

## Today's order (23 Dec 2026)

**What you can do now.** None of it stops or changes the old app. Start at the top: the first five are what the most waits on.

| | What you do | The clicks | What it unlocks |
|---|---|---|---|
| 1 | Answer the open questions. "All as recommended" is an answer, with a yes or no to live 4, which has no recommendation | `docs/decisions-to-check.md`, "Start here". If you only have a few minutes: live 1 to 8, Q1, Q9 and Q23 | Live 1 to 8: making the live server. Q1 and Q23: the stores' reviews. Q23 also crash reports (N). Q9: Apple's key (P) |
| 2 | See whether Airwallex has approved the real account | Q, step 1 | The saved cards, the live server and every real payment. Nobody wrote down whether it is approved |
| 3 | Send Airwallex the four emails. They can go today | J | The first real payment and the first payout wait for its written yes |
| 4 | Ask Airwallex and Stripe to move the saved cards, once the real account is approved | Q, steps 2 and 3, on the same day | The longest wait before the night |
| 5 | Google Calendar | E, items 1 and 2 | Asking Google for its approval (E, item 3) |
| 6 | A test build on your phones | Tell Claude "start the test build", then A from step 4 | You find what is wrong on a phone before Apple and Google do |
| 7 | Put the website's repairs on hicoach.app, as you decided on 23 Dec | T | Correct answers on the website. Nothing else waits on it |
| 8 | Four checks on Airwallex's test site | C2, one paste | You know before the first real payment that nobody is charged or paid twice |

**What waits for somebody else's yes**

| Who | To what | When you ask | How long, where they say so |
|---|---|---|---|
| Airwallex | The real account | Now, if it isn't approved yet | 1 to 3 working days, once it has everything it asked for |
| Airwallex | Taking payments on that account, a second application | As soon as the account is there | Some at once, else 1 to 2 working days |
| Airwallex | How HiCoach takes and pays out money, in writing | Now (J, email 2) | Not said |
| Stripe | A copy of the saved cards | On the day you write to Airwallex about the cards | 10 days, once it has everything it asked for |
| Airwallex | Reading that copy in | When Stripe's file is ready | Not said for the whole of it. Q has what is known |
| Google | HiCoach reading and writing calendars | After E, item 2 | Up to 10 days. Its check of the name and logo comes first, 2 to 3 working days |
| Airwallex | Apple Pay, Google Pay and PayNow on hicoach.app | After the live server is up | PayNow at once. The other two: not said |
| Apple | The new app | Row 10 below | Half within 24 hours, 9 out of 10 within 48 hours |
| Google Play | The new app | Row 10 below | Up to 7 days, longer in exceptional cases. Google says to allow at least a week |

Claude opened Apple's page, and Airwallex's on payments and PayNow. The other times are from Google's, Stripe's and Airwallex's own
help pages, read as extracts in a search engine. All on 23 Dec 2026.

**After these,** go on with row 6 of the next table.

**Two questions about the old app.** They are not steps. Nobody does either before you answer.

1. In the week before the night, may somebody settle by hand, in the old app, the refunds, requests and unfinished bookings it
   still has open (row 14)? Recommended: yes. The check on the night says no-go while the old app still owes a refund.
2. Apple's privacy answers belong to the app's page, not to a version, so pressing **Publish** changes the page of today's HiCoach.
   May that wait for the night, when v2 is released? Recommended: yes, unless Apple asks for it during the review (O, step 4).

The night (row 15) stops the old app. It starts only on the night you name.

**Four things that come back in many steps**

- **Cloud Shell.** Open `https://shell.cloud.google.com`, signed in as the owner of `hicoach-app`. Wait for a line that ends in `$`.
  Copy a whole grey block, paste it and press Enter. If a box says **Authorize**, press it.
- **The script `rehearsal.sh`.** Before a step that starts with `bash rehearsal.sh`, get the newest one. It prints nothing when it
  worked. If it says 404, tell Claude.

  ```sh
  curl -fsSL https://raw.githubusercontent.com/HiCoach-Pte-Ltd/HiCoach-v2/main/deploy/rehearsal/setup.sh -o rehearsal.sh
  ```

- **A GitHub variable, then the Staging run.** Open `https://github.com/HiCoach-Pte-Ltd/HiCoach-v2/settings/variables/actions`, press
  **New repository variable**, fill in the name and the value, and press **Add variable**. Then open
  `https://github.com/HiCoach-Pte-Ltd/HiCoach-v2/actions/workflows/staging.yml`, press **Run workflow**, leave the branch on `main`
  and press the green **Run workflow**. After a minute a new row shows at the top. It is done when it has a green tick. A red cross:
  send Claude its link.
- **A screen that doesn't look like its step.** Press nothing. Send Claude a picture of it with the letter and number of the step.
  Cover every key and password first.

## The order, from today to the week after the move

This is the whole order, and the only place that has it: each row sends you to the page with the clicks. "Your time"
leaves out the waiting. Rows 1 to 5 can all start today, in any order.

| | What | Where | Your time | It waits on |
|---|---|---|---|---|
| **Now** | | | | |
| 1 | Answer the open questions, and the eight about the live server | `docs/decisions-to-check.md`, "Start here"; `live.md`, "Questions for Joshua" | However long you like. "All as recommended" is an answer | Nobody |
| 2 | Start the move of the saved cards, at least 5 weeks before the night | Q | 30 minutes | Airwallex's approval of the real account, then Airwallex and Stripe, about 4 weeks |
| 3 | Send Airwallex the four other emails | J | 15 minutes | Nobody: they are written |
| 4 | A test build on your phones, and the tries | A | 15 minutes, then 30 for the tries | Codemagic, about 45 minutes |
| 5 | The test site: Google Calendar. Airwallex's messages and Apple Pay are done | E | 20 minutes | Google's approval, up to 10 days |
| **Weeks before the night** | | | | |
| 6 | Make the live server, with its jobs off | `live.md`, steps 1 to 6 | About 2 hours | Row 1, and Airwallex's approval of the real account |
| 7 | Crash reports, and Apple's key for closed accounts | N, P | 35 minutes | Row 6, and your sentence in the privacy policy for N |
| 8 | Rehearse the night on the live server while it is empty, then empty it. The old app keeps running, and v2's jobs stay off the whole time | H, then `cutover.md`, "The night on one page" | An evening | Row 6, and Claude beside you |
| 9 | hicoach.app moves, jobs on, the reviewers' sign-ins, watching | `live.md`, steps 7 to 10 | About 1 hour 15 minutes | Row 8 |
| 10 | Send the app to both stores, and hold the release | O (F is part of it) | About 1 hour | Rows 4, 7 and 9, then the stores |
| 11 | Put Airwallex's list of cards in, and look each card up | Q, step 5 | 15 minutes | Rows 2 and 6 |
| 12 | Copy the coaches' photos and videos | R | 20 minutes | Row 6 |
| **The week before** | | | | |
| 13 | Choose the night, and tell everyone a week ahead | `announcement.md` | An evening | Both stores' approval. Row 11 says who gets which message |
| 14 | **A question, not a step:** may what the old app still has open be settled in it by hand? See "Two questions about the old app" above | `cutover.md`, "Before the night" | Depends on the counts | Your yes |
| **The night, and after** | | | | |
| 15 | The night | `cutover.md`, "The night on one page" | 1 am to 5 am is the plan | Rows 6 to 14. Without the cards or the photos it can still go ahead |
| 16 | The first two days: look at what the jobs did | `cutover.md`, "The first two days" | A few minutes, morning and evening | |
| 17 | The first Sunday: approve the payouts | `docs/staff-handbook.md`, 2 | 10 minutes | |
| 18 | A week after: take the rehearsal copy down, and correct two answers on Google Play | I, and section 7 near the end of this page | 30 minutes | Claude, saying that the check is finished |

The times in rows 1, 3, 8, 13, 16 and 17 are guesses. The others are the ones the pages themselves give.

**Only if it is needed:** G (Google Play asks about full-screen notices), K (make old versions of the app update), L (something
looks wrong on the server), M (the fee changes). **Done:** B, C, D, D2 and D3.

## The steps, each under its letter

The letters are names, not an order. Every step has its clicks written out, here or in the page it points to. In the older list
further down, steps 0 to 3b are done. Step 4 is E, and what is left of step 5 is J.

### Q. Move the saved cards from Stripe to Airwallex (30 minutes of yours, then about 4 weeks of waiting)

**Start this first.** It waits on two other companies, and it can't be hurried on the night. If the cards move, a student
with a saved card has nothing to do. If they don't, everyone who pays by card is asked to add their card again.

What was checked: the spec holds what Airwallex confirmed to you on 30 Nov 2026. Stripe's and Airwallex's own pages don't
open from Claude's machine, so Claude read them only as extracts in a search engine on 23 Dec 2026. Anything marked
**(not checked)** wasn't seen on the screen. The pages, for you to open:
[Stripe](https://docs.stripe.com/get-started/data-migrations/pan-export) and
[Airwallex](https://www.airwallex.com/docs/payments/test-and-go-live/card-data-migration).

**Which cards go**

- Stripe copies the saved cards of the whole old account: 57 cards of 51 people on 18 Dec 2026. It is a copy. **Nothing is
  deleted or changed at Stripe**, and the old app goes on charging those cards until the night.
- Not in Stripe's copy: cards saved through Stripe's Link wallet, and past payments.
- HiCoach then takes only each person's default card that is still switched on in the old app, that Airwallex has checked,
  and that was issued in Singapore. Everyone else adds their card again.
- Don't close the old Stripe account, now or after the night. Its records stay readable there only while it is open.

**How long it takes**

| Step | Who | How long |
|---|---|---|
| Airwallex answers the first email | Airwallex | Not known |
| Stripe makes the file | Stripe | 10 days once it has everything, its page says. It doesn't say whether those are working days |
| Airwallex reads it | Airwallex | It works through requests once a week, and usually finishes the same day |

So start at least 5 weeks before the night. The file usually stops working after 30 days, and Airwallex wants about 10
working days left on it when it gets it: send it on as soon as you have it.

**The steps**

1. **Airwallex's real account must be approved first** (not the sandbox one). Open `https://www.airwallex.com/app` and sign in.
   - If it asks you to finish the application or to send documents, do that. Airwallex says it then takes 1 to 3 working days.
   - Then open **Payments** in the menu. If it says **Get started**, press that, fill in the form, choose cards, Apple Pay, Google Pay
     and PayNow, and press **Submit**. This is a second application. Some are approved at once, else it takes 1 to 2 working days, its
     page says. The answer shows in the same place. If a question on the form isn't clear, send Claude a picture of it first.
   - Tell Claude which of the two are approved.
2. **Send email 1 below to Neil at Airwallex.** Fill in the account ID: Airwallex → **Settings → Account details**. You don't have to wait
   for the answer before step 3. Stripe needs two things from Airwallex, and both are on
   [Airwallex's page with its public key](https://www.airwallex.com/docs/developer-tools/security/pgp-public-key-to-encrypt-card-data):
   the key itself (4096 bits), and a link to its proof that it may hold cards (the "PCI Attestation of Compliance").
3. **Ask Stripe for the copy.** Sign in to `https://dashboard.stripe.com` with the old app's live account (the switch
   **Test mode** must be off) as the account's owner. Open the Stripe page above and follow its link for exporting data
   **from Stripe to a third party**. It leads to a form of Stripe's support **(not checked: where the link sits, what the
   form is called)**. If you can't find it, open `https://support.stripe.com`, press **Contact support** and paste email 2
   below. Attach Airwallex's proof if its link gives you a file. If the link asks for a sign-in, send the email without it and pass
   the proof on when Neil sends it (email 1 asks for it).
   - What Stripe will ask for: who receives the cards (Airwallex), that proof, and a public encryption key of
     4096 bits or more, on a web address that belongs to Airwallex.
   - What you should see: a confirmation with a case number. Stripe may ask you to confirm that you own the account.
4. **Pass the file on.** Stripe sends it to Airwallex, or gives you a way to download it: do what Airwallex said in its
   answer to email 1. The file is locked, and only Airwallex can open it. Still, never put it in a chat, in the code or in
   an email to anybody else.
5. **Airwallex sends a list back.** It has one row for each card: Airwallex's own references for the person and the card,
   Stripe's references, whether the card passed, and the reason if it didn't. It has no names and no card numbers.
   - Keep it on your computer. **Don't send the list to Claude and don't put it in the code.** Open it and send Claude
     only its first line, the headings, and how many rows it has.
   - Claude checks that HiCoach can read those headings.
   - Then put it in the live Google project, once that is made (`docs/deploy/live.md`, steps 1, 2 and 6) and has
     Airwallex's real keys. Open Google's Cloud Shell (as in B, step 1), press the three dots → **Upload** and choose the
     file. Get the script (`docs/deploy/live.md`, "Get the script") and run these, with the file's own name:

     ```bash
     bash rehearsal.sh live cards-list ~/list.csv
     rm ~/list.csv
     bash rehearsal.sh live cards-lookup
     ```

     What you should see: "The list is kept", then counts. Compare "rows in the list" with the number Airwallex says it
     sent, and send Claude the counts. This writes nothing in HiCoach and charges nobody.
   - Keep the file on your computer until the night has gone well, then delete it: after a no-go, taking v1's copy away
     deletes the list in Google Cloud too. On the night it is read into v2 (`docs/deploy/cutover.md`, step 7).
6. **Ask for a second copy 3 weeks before the night**, for cards people added after the first one. Send the same two emails
   again, with the date of the first copy. Anyone who adds a card after that second copy adds it again in the new app.

**Who tells the students whose card didn't move.** You do, a week before the night, with the version "The card didn't move"
in `docs/deploy/announcement.md`. To find them: in Airwallex's list, take the rows that give a failure reason, aren't
verified or have a country other than Singapore, and paste each "External customer ID" (it starts with `cus_`) into the
search box at the top of Stripe's dashboard. The person's name and email show there. After the night, HiCoach also asks
them itself: the app tells anyone with a card lesson coming up and no card, once a day.

**Email 1: to Airwallex (Neil)**

> **Subject:** Moving our saved cards from Stripe to Airwallex
>
> Hi Neil,
>
> HiCoach is a Singapore app where students book and pay sports coaches. Our account ID is `[ACCOUNT ID]`.
>
> On 30 November Airwallex confirmed that it can import our customers' saved cards from Stripe. We'd like to start. It is about 60
> cards. I'm asking Stripe for the export today. We understood that the import is free: please tell me if it isn't.
>
> Please tell me:
> 1. Is the public key on airwallex.com/docs/developer-tools/security/pgp-public-key-to-encrypt-card-data the one Stripe should use?
> 2. Where do I upload Stripe's file? Or can Stripe send it to you?
> 3. On which day do you run your weekly batch, and how many days before it do you need the file?
>
> Please also send me your current PCI Attestation of Compliance. Stripe asks for it before it hands over cards.
>
> We charge these cards after each lesson, when the customer isn't there. Please import them as merchant-initiated, unscheduled. We're
> asking Stripe to include the original transaction reference for each card.
>
> When it's done, please send us the result as a CSV file, one row for each card, with these columns:
> - Airwallex consent ID
> - Airwallex customer ID
> - Airwallex payment method ID
> - External Card ID (Stripe's payment method ID, which starts with pm_ or card_)
> - External customer ID (Stripe's customer ID, which starts with cus_)
> - Migration failure reason
> - Migration finish time
> - Is verified
> - Card issuing country (the two-letter code, for example SG)
>
> The first eight are in your documentation. **The last one isn't, and we can't use a card without it:** we only take
> cards issued in Singapore. If it can't be in the file, how can we get it for each card?
>
> Three more questions:
> 1. What does "Migration failure reason" say when nothing went wrong? Is it empty?
> 2. Can we send a second, smaller file about three weeks later, for cards added after the first? Would a card that is in
>    both files keep the same consent ID?
> 3. Can we try this in the sandbox first, with a made-up file?
>
> Thank you,
> Joshua
> HiCoach

**Email 2: to Stripe support (or paste it into the form)**

> **Subject:** Export of our saved cards to Airwallex
>
> Hello,
>
> We're moving our card payments from Stripe to Airwallex. Please export the saved cards and customers of our account to
> Airwallex, as described on docs.stripe.com under "PAN export". It is about 60 cards.
>
> - Receiving processor: Airwallex, PCI DSS Level 1. `[KEEP ONE: Its Attestation of Compliance is attached. / Please tell me if you need
>   its Attestation of Compliance.]`
> - Its PGP public key (4096 bits): https://www.airwallex.com/docs/developer-tools/security/pgp-public-key-to-encrypt-card-data
> - Where the file goes: to me, and I forward it to Airwallex. If you can send it to Airwallex yourselves, please tell me how.
>
> Please include for each card:
> - your customer ID and your payment method or card ID
> - the card's details and expiry
> - whether it was saved for payments the customer makes or payments we make, and the reason for ours (unscheduled)
> - the original transaction reference (the network transaction ID), where you have it. Airwallex needs it to charge the
>   card later without the customer there.
>
> Please don't delete or change anything in our Stripe account. It stays open and goes on charging these cards for now.
>
> Could you also tell me:
> 1. How long it takes, and how long the file can be downloaded for?
> 2. Can we ask for a second export in about three weeks, for cards added after this one?
> 3. Which cards are left out, for example cards saved with Link, and how many of ours that is?
>
> Thank you,
> Joshua
> HiCoach

### R. Coaches' photos and videos: a read-only key to v1's storage (20 minutes, a week or more before the night)

Without this every coach adds their photo and video again. The key can only list and read v1's files. It can't change or
delete anything, and you switch it off when the copying is done. **None of these clicks were checked on the screen**: Claude
has no sign-in to AWS and must not reach v1's files.

**Part 1: the key (10 minutes)**

1. Find the name of v1's storage. AWS console, signed in as for section 0 → search **S3** → **Buckets**. It is the one that
   holds the app's files: hundreds of files whose names are random letters and digits. If more than one looks like that,
   stop and tell Claude how many files each has.
2. AWS console → search **IAM** → **Policies** → **Create policy** → **JSON**. Delete what is there, paste this, and put the
   bucket's name in both places where it says `V1-BUCKET`:

   ```json
   {
     "Version": "2012-10-17",
     "Statement": [
       { "Effect": "Allow", "Action": "s3:ListBucket", "Resource": "arn:aws:s3:::V1-BUCKET" },
       { "Effect": "Allow", "Action": "s3:GetObject", "Resource": "arn:aws:s3:::V1-BUCKET/*" }
     ]
   }
   ```

   Press **Next**, name it `hicoach-v1-files-read`, and press **Create policy**.
3. **IAM → Users → Create user**. Name: `hicoach-v1-files-read`. Leave the box for console access unticked. **Next** →
   **Attach policies directly** → tick `hicoach-v1-files-read` → **Next** → **Create user**.
4. Open that user → **Security credentials** → **Access keys** → **Create access key** → **Other** → **Next** → **Create access key**.
   It shows the secret only once, and you need both values again on the night: put them where you keep HiCoach's other passwords.
   **Never put either value in a chat or in the code.**

**Part 2: copy the files (10 minutes)**

This needs the live Google project (`docs/deploy/live.md`, step 1), and a rehearsal copy of v1 with the import run on it, which
gives the names of the files. Only coaches' photos and intro videos are copied: no chat photos and no certificates.

1. Google's Cloud Shell, with the newest script ("Four things that come back in many steps", above). Get the names:

   ```bash
   bash rehearsal.sh import files | tee ~/v1-files.txt
   ```

   What you should see: "Files to copy from v1's storage: " and a number.
2. Paste this. It asks for the bucket's name and the two values of the key. The secret doesn't show while you paste it.

   ```bash
   read -r -p "v1's bucket name: " V1_BUCKET
   read -r -p "Access key ID: " AWS_ACCESS_KEY_ID
   read -r -s -p "Secret access key: " AWS_SECRET_ACCESS_KEY; echo
   export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_DEFAULT_REGION=ap-southeast-1
   gcloud storage buckets create gs://hicoach-live-v1-files --project hicoach-live --location=asia-southeast1 \
     --uniform-bucket-level-access --public-access-prevention
   sed -n 's/^file: //p' ~/v1-files.txt | sed "s#^#s3://$V1_BUCKET/#" |
     gcloud storage cp --read-paths-from-stdin gs://hicoach-live-v1-files/
   gcloud storage ls gs://hicoach-live-v1-files | wc -l
   unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
   ```

   What you should see: the last number is the number from step 1. If a line says `AccessDenied` or names `KMS`, send
   Claude that line without the key.
3. AWS console → the user's **Security credentials** → **Access keys** → **Actions → Deactivate**. On the night, do part 2
   once more for files added since, with the key made active again (**Actions → Activate**), then delete the user. That night the names come from
   the live server: `bash rehearsal.sh live import files | tee ~/v1-files.txt`, after the import. The line that makes the
   bucket then says it is there already, which is fine.
4. Tell Claude the two numbers. Putting the files into v2 is `docs/deploy/cutover.md`, step 9b. After it has worked, delete
   the copies: `gcloud storage rm -r gs://hicoach-live-v1-files`.

### A. A test build on your phones (15 minutes of yours, about 45 minutes of waiting, then 30 minutes of tries)

You tell Claude to start it, or press one button on Codemagic. It builds the app for both phones and sends the iPhone app to
TestFlight and the Android app to Google Play's internal testing. Nothing goes to the public. Claude has no phone, so the tries are yours.

**What is known (23 Dec 2026).** Both apps built and were signed on Codemagic on 18 Dec (its builds 9 and 11). Build 12, on
19 Dec, reached Google Play. Nobody wrote down whether its iPhone app arrived in TestFlight, or any try on a phone. Since
then the icon, the name, the launch screen, one notice icon, Apple's privacy file and one small library have changed.
Claude checked those files by reading them. Codemagic, App Store Connect and Play Console need your sign-in, so **the
names of the buttons there were not checked on the screen**. TestFlight's names are from Apple's help pages, opened on 23 Dec.
Codemagic's and Google's were compared with extracts of their help pages. If one isn't there, send Claude a screenshot.

**Before you start**

- **It takes the place of the HiCoach you have now.** The test app is the same app to your phone, so today's HiCoach goes
  from that phone. Your account and lessons there are safe. To get it back: delete the app, then install HiCoach from the
  App Store. On Android, open the testers' link from step 5 and leave the test first. If you need today's app every day,
  use another phone.
- **The test app talks to the test site**, with made-up people and no real money. Your own HiCoach sign-in doesn't work
  there. You need the sample people's password, the one you chose for Daniel. If you don't have it:
  `https://console.cloud.google.com` → project `hicoach-app` → search for **Secret Manager** →
  `staging-sample-coach-password` → the three dots beside the version → **View secret value**. Don't send it to anyone.
- **Do the tries between 8 am and 10 pm.** At night a new request comes without the alarm, on purpose.
- **Start when the code is resting.** Open
  `https://github.com/HiCoach-Pte-Ltd/HiCoach-v2/actions/workflows/mobile.yml?query=branch%3Amain`. The top row should have
  a green tick. A yellow circle is still running: wait about 15 minutes. If it has a red cross, ask Claude to mend it
  first, because the build would stop at the same place. A grey row was cancelled by a newer one: ask Claude which to use.

**The steps**

Claude can do steps 1 to 3: tell it "start the test build", in a session that runs in the Default environment. Then go on with step 4.

1. On a computer, open `https://codemagic.io/apps` and sign in.
2. Open **HiCoach-v2** and press **Start new build**. Choose the branch **main** and the workflow **Release candidate →
   TestFlight + Play internal testing**, then press **Start new build**.
   - What you should see: a list of steps that turn green one by one. You can close the page. Codemagic emails
     hicoachpteltd@gmail.com when it ends.
3. Wait about 45 minutes. If a step turns red, find it in "If a step turns red" below.
4. **The iPhone.**
   1. On the computer, open `https://appstoreconnect.apple.com` → **Apps** → **HiCoach** → **TestFlight**. The new build is
      under **2.0.0** (in the menu on the left, under **Builds**, press **iOS**). "Processing" is normal for up to 30 minutes.
   2. If it says **Missing Compliance**, press **Manage** beside it, or the build's number and then **Provide Export Compliance
      Information**, and answer Apple's question about encryption. Press **Save**. Until you do, the build can't be installed. It is your declaration to Apple. The facts: HiCoach has no encryption of its own
      making, it uses https, and it keeps the sign-in in the phone's own locked storage. If you answered this for the old
      app, the same facts applied. If you aren't sure, send Claude a screenshot of the choices before you answer.
   3. In the menu on the left, under **Internal Testing**, open the group. Your Apple Account's email must be in its list. If it
      isn't, press **Invite Testers**, tick yourself and press **Add**. The new build should be in the group's list too. If it
      isn't, press **Add Builds**, choose it, press **Next**, type "Test build" as what to test, and press **Add**.
   4. On the iPhone, install **TestFlight** from the App Store, sign in with that same Apple Account and open it. Press
      **Install** (or **Update**) beside HiCoach. It should say version 2.0.0 and the build's number.
5. **The Android phone.**
   1. On the computer, open `https://play.google.com/console` → **HiCoach** → **Test and release → Testing → Internal
      testing**. The new build waits there as a draft. Open it with **Edit release**.
   2. Press **Next**. Google shows an error about the **advertising ID**. It is about the old app, and you skipped it on
      19 Dec: press **Release without permission**. Then press **Save and publish** and confirm. This reaches the
      testers only.
   3. Open the **Testers** tab. The Google account of your phone must be on a ticked list. Press **Copy link** and send the
      link to the phone.
   4. On the phone, open the link, accept, and follow it to Google Play. Press **Install** or **Update**. The test version
      can take some minutes to show. If Play offers only **Open**, wait and look again.
6. Do the tries: `docs/roadmap.md`, "The tries on a test build". They take about 30 minutes. Send Claude what you saw.

**If a step turns red**

Nothing is broken: the build stopped before it sent anything, unless the red step is **Publishing**. Click the red step to
see its last lines. Send Claude the step's name and those lines whenever the table doesn't help.

| The red step | What it most likely means | What you do |
|---|---|---|
| Before the first of our steps, with "signing", "certificate" or "profile" | Codemagic can't find what it signs the iPhone app with | Step 1b, near the end of this page, then start again |
| Check app settings are present | The test site's address is missing in Codemagic | Codemagic → **Teams → Global variables and secrets** → group `hicoach_app_config`: `API_BASE_URL` must be `https://hicoach-backend-staging-139369729295.asia-southeast1.run.app`. Then start again |
| Check code, or Run tests | The code changed while it was being worked on, or one test failed by chance. That happened once in December and the next try passed | Look at the GitHub page above. If its top row is green, start again once. If it is red, or the same step fails twice, tell Claude |
| Work out the next build number, with "agreement" | Apple wants a new agreement accepted | `https://developer.apple.com/account` and App Store Connect → **Business**: read and accept what waits there. Then start again |
| Work out the next build number, anything else | Apple's or Google's key in Codemagic was refused | Start again once, then tell Claude |
| Build Android App Bundle | Something in the Android files. Claude couldn't build them here | Send Claude the last 30 lines |
| Build iOS app (IPA), with "doesn't include" | The signing profile is older than what the app asks for | Step 1b, then start again |
| Build iOS app (IPA), anything else | Something in the iPhone files | Send Claude the last 30 lines |
| Publishing | One store said no. The other may still have the app | Look at both stores first (steps 4 and 5). With "full-screen intent": G, then start again. Anything else: send Claude the lines |

Two more things can happen after a green build:

- **An email from Apple with "ITMS-" and a number.** Apple found something in the iPhone app, and it won't show in
  TestFlight. Send Claude the whole email.
- **A line about "beta review" that failed.** Codemagic also asks Apple to look at the app for testers outside HiCoach. You
  are an internal tester, so you don't need it.

Each try uses about 45 of the 500 free minutes a month. Claude can also start the build, and read what went wrong, in a
session that runs in the Default environment: the Codemagic token is only there.

### T. Put the website's repairs on hicoach.app (2 minutes)

You decided this on 23 Dec 2026. It is yours because pressing the button changes the live website. The repairs: a button that was
hidden on tablets, the picture that shows when a link is shared, and answers that no longer matched the rules.

1. Open `https://github.com/HiCoach-Pte-Ltd/HiCoach-v2/pull/670` and sign in.
2. Scroll to the bottom. If it says that the branch has conflicts, or a check is red, stop and tell Claude "mend #670".
3. Press the green **Squash and merge** (if it says **Merge pull request**, press the small arrow beside it and choose **Squash and
   merge**), then **Confirm squash and merge** **(the names are from memory)**.
4. What you should see: a purple **Merged**. Wait until the top row of
   `https://github.com/HiCoach-Pte-Ltd/HiCoach-v2/actions/workflows/website.yml` has a green tick. Then `https://hicoach.app`, on a
   tablet held upright, has a green "Get the app" button with its words. If it doesn't, tell Claude.

### B. Let the test bucket accept "don't replace a file" (2 minutes)

Done, 21 Dec 2026: you ran the paste and the bucket lists the header. The code change is made: an upload
link now works for one file only. Nothing more to do here; the steps stay for the record.

You agreed on 21 Dec 2026 that this can change. Claude has no Google Cloud sign-in, so it is one paste. It
closes a gap: today a file sent on a disagreement can be swapped for another for 15 minutes.

1. Open `https://console.cloud.google.com`, pick the project `hicoach-app` at the top, and press the **>_**
   button at the top right (Cloud Shell). Wait for the line ending in `$`.
2. Paste this and press Enter:

   ```sh
   BUCKET=hicoach-staging-media
   cat > /tmp/cors.json <<'JSON'
   [{"origin": ["https://coach.hicoach.app", "https://hicoach-coach.web.app",
                 "https://hicoach-backend-staging-139369729295.asia-southeast1.run.app"],
     "method": ["PUT", "GET"],
     "responseHeader": ["Content-Type", "x-goog-content-length-range", "x-goog-if-generation-match"],
     "maxAgeSeconds": 3600}]
   JSON
   gcloud storage buckets update gs://$BUCKET --cors-file=/tmp/cors.json
   gcloud storage buckets describe gs://$BUCKET --format="value(cors_config)"
   ```

3. What you should see: the last line lists `x-goog-if-generation-match` among the headers.

### C. Airwallex test keys (15 minutes)

Done (Joshua, 21 Dec 2026: "THIS IS DONE ALR 2 WEEKS AGO"; he added a new version of the API key on 21 Dec).
Not checked by Claude: the `STAGING_AIRWALLEX` variable can't be read from a cloud session, and whether PayNow
is on in the sandbox. "Your card" on the test site's Account page shows the variable is set.

Unblocks: adding a card on the test site, and PayNow at the package checkout (one of slice 5's three
pieces). These are test keys: they only work with Airwallex's test cards and move no real money.

Steps: `docs/deploy/staging.md`, step 7. In short: sign up or sign in at
`https://www.sandbox.airwallex.com`, then **Account → Developer → API keys**, create a key, keep the page
open; paste the Cloud Shell block from step 7 (it asks for the Client ID, then the API key; neither shows on
screen); then in GitHub, HiCoach-v2 → **Settings → Secrets and variables → Actions → Variables → New
repository variable**, name `STAGING_AIRWALLEX`, value `1`; then **Actions → Staging → Run workflow**.

For PayNow, also: in the sandbox, **Payments → Payment methods** (Airwallex may call it **Settings →
Payment methods**), check that **PayNow** is on, and turn it on if it isn't. Tell Claude when it is.

### C2. Four checks on Airwallex's test site, in one command (5 minutes, on a computer)

Not run yet (23 Dec 2026): Claude tried it only against a stand-in for Airwallex and one for Google Cloud.

What it shows: that nobody is charged, refunded or paid out twice when an answer from Airwallex gets lost. HiCoach asks again then,
and counts on Airwallex saying no in certain words. Those words are from Airwallex's own pages, and nobody has seen the real ones. No
real money moves, and nothing changes in the app.

1. Once only: the test site needs a saved test card. Open `https://hicoach-backend-staging-139369729295.asia-southeast1.run.app/account/card`,
   signed in as a student. If it shows a card that you typed in there, go to step 2. If not, add Airwallex's test card
   `4035 5010 0000 0008`, with any later date and any 3 digits. A card added with Apple Pay or Google Pay isn't used.
2. Open Cloud Shell ("Four things that come back in many steps", above). Paste this and press Enter:

   ```sh
   curl -fsSL https://raw.githubusercontent.com/HiCoach-Pte-Ltd/HiCoach-v2/main/deploy/staging/airwallex-checks.sh -o airwallex-checks.sh && bash airwallex-checks.sh
   ```

3. Wait about 3 minutes. It prints the four checks. Each says what should come out, what came out, and **right** or **tell Claude**.
   The last line is one of these:
   - "All 4 are right. Nothing more to do."
   - "Not right yet", with the numbers. Copy everything it printed and send it to Claude. It holds no key and no card. If a check says
     "Not tried" with something to do, do that first and paste the line from step 2 again.

You can run it as often as you like. Each run leaves a test charge of S$10, a test refund of S$4 and a test payout of S$10 in the sandbox.

### D. Airwallex's messages (10 minutes, after C)

Done: the test site's run of 23 Dec 2026 had the setting on, and it can't start without the stored key. Not seen yet: a message
arriving. Claude looks for one during the tries of refunds and payouts. Nothing for you to do; the steps stay for the record.

Unblocked: trying refunds, disputes and payouts on the test site. Steps: `docs/deploy/staging.md`, step 9
(five clicks in the sandbox, one Cloud Shell paste, then the GitHub variable `STAGING_AIRWALLEX_WEBHOOK` =
`1`).

### D2. Set up Apple Pay on the right sandbox account, then try it (10 minutes, on an iPhone)

Done, 22 Dec 2026: you tried it on the test site with an iPhone, and S$40 was held and not taken. hicoach.app needs the same later,
in the real account (`docs/deploy/live.md`). What follows is for the record.

The sandbox has two accounts. Apple Pay was set up on **Joshua Tan**, but the test site uses **HICOACH PTE. LTD.**, so
its button didn't show until the address was added there too: `docs/deploy/staging.md`, step 13, items 5 and 6.

### D3. Switch on Google Pay in the sandbox (5 minutes, on a computer)

Done, 23 Dec 2026: Google Pay and PayNow are on, and Joshua tried Google Pay (`docs/deploy/staging.md`, step 14).

### E. Google Calendar (20 minutes, then Google's review)

Not done yet: on 23 Dec 2026 the test site ran without the key.

1. `docs/deploy/staging.md`, step 11: items 2 to 4 in the Google Cloud console, then its Cloud Shell paste, which ends with "Done.".
   Only after that, the GitHub variable `STAGING_GOOGLE_CALENDAR` = `1` and a Staging run. The other way round, the test site
   can't start. If that happens, delete the variable and run Staging again.
2. Connect your own Google account once, in two places, after the Staging run is green. The password of both sample people is the
   one you chose for Daniel (A, "Before you start", says where to read it).
   - In the coach app, `https://coach.hicoach.app`, signed in as daniel@example.sg: **Settings → Google Calendar →
     Connect Google Calendar**, choose your Google account, **Advanced → Go to HiCoach**, tick the boxes,
     **Continue**. You should land back on the app with "Connected".
     No **Google Calendar** row in Settings means that item 1 isn't finished.
   - On the student pages, signed in as lisa.moh@example.sg: open
     `https://hicoach-backend-staging-139369729295.asia-southeast1.run.app/account/calendar`, then the same.

   Send Claude what each page said at the end.
3. Asking Google to approve HiCoach (once 2 works): Google Cloud console → **Google Auth Platform →
   Verification centre → Prepare for verification**. Ask Claude for the text and the video script first; it
   writes the reason for each of the three permissions and a 1-minute script. You record the video on your
   computer (a coach connecting a calendar on the test site, in English, with the whole address of Google's page in the picture),
   upload it to YouTube as **Unlisted**, paste its link and the text into the form, and press **Submit for verification**.
   - Google answers by email, within up to 10 days, its page says. The review stops until you reply, so send Claude each email the
     same day.
   - Google also checks that you own every web address in HiCoach's settings. The test site's address ends in `run.app`, which is
     Google's own, so it may ask for that one to come out. Then stop and tell Claude: the request may have to wait for the live
     server.

### F. App Store Connect: the App Privacy answer (5 minutes, before the first App Store release of v2)

1. Open `https://appstoreconnect.apple.com` → **Apps** → **HiCoach**.
2. In the left column, press **App Privacy**.
3. Under **Data Types**, press **Edit**. Tick **Other Data Types** (in the "Other Data" group; Apple has no
   "calendar" type, so this is the closest. Recommended: Claude's choice, 21 Dec 2026). Press **Save**.
4. Apple asks about the new type. Answer: used for **App Functionality** only; **linked to the user's
   identity**: Yes; **used for tracking**: No. Press **Save**.
5. Don't press **Publish** yet: it changes the page of today's HiCoach ("Two questions about the old app", at the top).

This answer is for the busy times the iPhone app sends HiCoach from Apple Calendar (slice 9).

This is one row of what Apple has to be told. The whole list is in `docs/deploy/store/privacy-forms.md`: do them together.

### G. Google Play: the full-screen notice form (5 minutes, only if Play asks)

Play didn't ask for it on 18 Dec 2026. If a later build is refused with "You must let us know whether your
app uses any full-screen intent permissions":

1. Play Console → HiCoach → **Monitor and improve → Policy and programs → App content** (or its **Need attention** tab).
2. Open **Full-screen intent** → **Start** (or **Manage**).
3. Answer that the app uses it, for the coach's new lesson request alarm, and that HiCoach is **not** a
   calling or alarm-clock app. The words are at the end of `docs/deploy/store/reviewer-notes.md`. **Save**, then **Submit**.

### H. A new copy of v1 for the rehearsal (10 minutes, when Claude asks)

Claude asks before the import's checks need fresh counts. Then:

1. AWS console → **IAM → Users → `hicoach-rehearsal-claude` → Security credentials → Access keys**. If the key
   shows **Inactive**: **Actions → Activate**. (Section 0 below has what to do if there is no key.)
2. Tell Claude. It copies v1's database on AWS without changing anything there and gives you a block of
   download addresses. They work for about an hour, so do step 3 straight away.
3. In Google Cloud's Cloud Shell, with the newest script ("Four things that come back in many steps", at the top), paste
   `bash rehearsal.sh load`, then paste the block when it asks, and press Enter. Wait for "Loaded" (10 to 60 minutes) and send Claude the counts it prints
   (`docs/deploy/rehearsal.md`, "Loading a copy of v1", says what you should see).
4. AWS console, the same page as step 1: **Actions → Deactivate**.

### I. After the move to v2 is checked (15 minutes, once)

1. Cloud Shell, with the newest script: `bash rehearsal.sh destroy`. Type `hicoach-rehearsal` when asked. It
   deletes the rehearsal copy and its site.
2. AWS console → **IAM → Users → `hicoach-rehearsal-claude`** → **Delete**, and type the name to confirm.
3. Optional tidy-up, Cloud Shell: `gcloud secrets delete staging-openweather-api-key --project hicoach-app`
   (unused since 12 Dec 2026).
4. The two link files (`/.well-known/apple-app-site-association` and `/.well-known/assetlinks.json`) are
   checked by Claude before the switch, not after; nothing to do here.

### J. Airwallex: four emails (15 minutes)

They are written: **`docs/deploy/airwallex-emails.md`**. You copy each one, fill in the name, the account ID and your own name, and send it
from your HiCoach email to your contact at Airwallex (Neil). That page says where the account ID is, what to do when no answer comes, and
what each answer unlocks. All four can go today, and number 2 matters most.

1. What nine things cost, for example a saved card, a refund, a chargeback and a payout.
2. The written yes to HiCoach's setup, which Neil gave by word on 11 Dec 2026. Real payments and payouts wait for it.
3. HICOACH on students' card statements.
4. Whether the account is ready for Apple Pay, Google Pay and PayNow on hicoach.app.

When an answer comes, paste it to Claude without the account ID.

### K. Making old versions of the app update (2 minutes, only when an old version must stop working)

Nothing to do now. Use this after launch, when a version of the app must no longer be used. Everyone on
an older version then sees "Update HiCoach" with one button to the App Store or Google Play, and can't use
the app until they update. iPhones and Android phones each have their own oldest version. Since 22 Dec 2026
it is set in the admin panel, not in Google Cloud; any staff member can do it. Tried on the build machine
in a browser; not tried on a real phone yet.

Before you start: the newer version must already be out in that store for everyone. If it is still in
review or in a staged rollout, people are told to update to a version they can't get.

1. Open the admin panel (`https://admin.hicoach.app` once the live site is up; on the test site, the
   test site's address followed by `/admin`) and sign in with your HiCoach Google account.
2. Press **App versions** in the bar at the top.
3. You see two boxes, **iPhones** and **Android phones**. Each lists the versions people are signed in
   with now, and how many phones have each.
4. In the box you want, type the oldest version still allowed into **Oldest version allowed**, as the store
   shows it: numbers and dots only, for example `2.1.0`. It is not the build number. Version 2.1.0 itself
   keeps working; 2.0.9 and older must update.
5. Press **Save**, then **OK** on the question that pops up.
6. What you should see: a green line, "iPhones need HiCoach 2.1.0 or newer.", and "Must update" beside each
   older version in the list. It takes effect at once: a phone is told the next time the app is opened.

If the page refuses with "No phone has HiCoach 2.1.0 or newer yet", nobody is signed in with that version
or a newer one, so everyone would be locked out. Check the version number, or wait until the new version is
in the store and at least one phone has it.

To undo it: clear the box and press **Save**. The page then says "Every version is allowed."

### L. Reading what went wrong on the server (3 minutes, only when something looks wrong)

Nothing to do now. When the server catches a problem and carries on (a photo that couldn't be deleted, a
notice that couldn't be sent, a closed coach who couldn't be paid), or a page or a job fails altogether, it writes one
line to its log that starts with "Error report:". Google keeps this log for 30 days. Until crash reports are set up (N below), it is
the only place those lines go; after that it is still where the words are, because a crash report holds none.
Not tried on the test site yet.

1. Open `https://console.cloud.google.com` and pick the project at the top: `hicoach-app` for the test site, `hicoach-live` for the live
   one.
2. In the search box at the top, type **Logs Explorer** and press it in the list.
3. In the box that says "Search all fields", type `"Error report:"` with the quote marks, and press
   **Run query**.
4. At the top right, press the time (it says "Last 1 hour") and choose **Last 7 days**.
5. What you should see: one line for each problem, the newest first. Each says what kind of problem it was,
   a sentence about it, and what it was about (for example `"coach_profile_id":"..."`). No lines means
   nothing went wrong in that time.
6. Copy the lines into a chat with Claude and ask what they mean. The "context" part of a line holds ids,
   not names, emails or phone numbers. Read the sentence before it once before you paste: it is whatever
   the outside service (Google, Airwallex) answered.

### M. Changing HiCoach's fee (5 minutes, only when the fee must change)

Nothing to do now. Use this when the fee must change. Only the staff who approve payouts can do it; other
staff can read the page. A change starts at least 14 days ahead, and every coach gets a notice in the app
and an email as soon as you save. Tried on the build machine in a browser; not tried on the test site, and
no email has reached a real inbox yet.

Before you start: read "Changing the fee" under "Questions for Joshua" in `docs/roadmap.md`. It lists what a
change does and doesn't reach, and the choices you can still change.

1. Open the admin panel and sign in with your HiCoach Google account, as in K.
2. Press **Fee** in the bar at the top, beside **Promo codes**.
3. **In force now** shows today's fee. Under **Change the fee** there are five boxes, filled with today's
   numbers:
   - **Percentage of each payment**: 0 to 20, for example `3.6`.
   - **Amount for each payment, in S$**: 0 to 10, for example `1` or `1.50`.
   - **Amount for a package, in S$**: 0 to 10.
   - **Amount for each hour of a package, in S$**: 0 to 10.
   - **Start day**: at least 14 days from today. The new fee starts at midnight at the start of that day.
4. Change the boxes that change and press **Check the change**. Nothing is saved yet.
5. Read the next page. It shows today's fee beside the new one, the lowest card payment under each, what a
   coach receives from an S$80 lesson and from a 10-hour package sold for S$700 under each, and who the
   change reaches. If a number is wrong, press **Go back and edit**.
6. Press **Save the change and tell every coach**.
7. What you should see: a green line, "Saved. The fee changes on Tue 5 Jan 2027. Every coach is being told
   now.", and a box **Coming on Tue 5 Jan 2027** with the new numbers. Reload the page after a minute:
   **Coaches told in the app** should be the number of coaches. If it stays at 0, tell Claude.

To call it off: press **Cancel this change** in the **Coming on** box, then **OK**. This works until one
hour before the start day. Every coach is told that it is off. After the fee has started, the way back is a
new change, again 14 days ahead.

On the start day, by hand: the website still says "3.6% + $1 per payment" in its menu on every page and on
the home page (the top lines, the example and "What does HiCoach cost?"). Ask Claude to change those words
on that day. If the coach terms should promise the 14 days, that is a change to the terms, which is yours.

### N. Crash reports: set up Sentry (20 minutes, once, before launch)

Sentry is the service that tells you when the server or the app hits an error, and where in the code. The
code for it is in place and switched off: nothing is sent to Sentry until its address (Sentry calls it a
"DSN") is filled in. Sentry's own pages can't be opened from here. Most names in items 2 and 5 were found in extracts of its
help pages (23 Dec 2026), but not **Data Scrubber** and **Use Default Scrubbers**. The others may be slightly different.

What a report holds: the kind of error, the lines of code it went through, the page or job it happened in, the
app's version and the phone's system version. It holds no name, email, phone number, message, account number
or address of a page somebody opened, and not the words of the error. For the words of a server error, find the
same minute in its log (L; if the search finds nothing, leave the search box empty).

Before you start:

- The privacy policy doesn't mention crash reports yet, and its words are yours (Q23). Don't do items 6 and 7 until
  the sentence is on `hicoach.app/privacy`. Items 1 to 5 can be done before.
- Tell Claude "add the Sentry lines" before item 6. It adds them to `.github/workflows/staging.yml`, where they aren't yet
  (23 Dec 2026). Without them the server's address goes nowhere and nothing is sent. The phone builds (item 7) are
  ready for theirs.
- When you do item 7, tell Claude: the app's own privacy file then has to list crash reports too
  (`mobile/ios/Runner/PrivacyInfo.xcprivacy`).

1. Open `https://sentry.io/signup/` and sign up with the HiCoach Google account (`hicoachpteltd@gmail.com`).
2. It asks for an organization. Name: `HiCoach`. **Data Storage Location**: choose **European Union**
   (Recommended: Claude's choice, 23 Dec 2026; the other choice is the United States, and it can't be changed
   later). Press **Create Organization**.
3. Stay on the free **Developer** plan. It keeps reports for 30 days, inside the 90 days the retention policy
   allows. The paid plans keep them for 90.
4. Make two projects. For each: **Projects** in the left column → **Create Project**, choose the platform, type
   the name, press **Create Project**, then copy the **DSN** from the page that opens (it starts with
   `https://` and has `ingest` in it) into a note. Skip the rest of that page: the code is in place.
   - Platform **Ruby**, name `hicoach-server`.
   - Platform **Dart**, name `hicoach-app`.
   To see a DSN again: **Settings → Projects →** the project **→ Client Keys (DSN)**.
5. Tell Sentry to keep no internet addresses. For each of the two projects: **Settings → Projects →** the
   project **→ Security & Privacy**:
   - Turn on **Prevent Storing of IP Addresses**.
   - Leave **Data Scrubber** and **Use Default Scrubbers** on.
   - Under **Advanced Data Scrubbing**, press **Add Rule**: Method **Remove**, Data Type **Anything**, Source
     `$user.geo.**`, then **Save Rule**. (Sentry otherwise works out a rough place from the address.)
6. The server's DSN. In GitHub, HiCoach-v2 → **Settings → Secrets and variables → Actions → Variables → New
   repository variable**, name `STAGING_SENTRY_DSN`, value the DSN of `hicoach-server`. Then **Actions →
   Staging → Run workflow**. A DSN isn't a password: it can only be used to send reports in.
7. The app's DSN. Paste the DSN of `hicoach-app` to Claude: it isn't a password, and Claude puts it in Codemagic as `SENTRY_DSN`. It
   is in the next build (A above). By hand: Codemagic → **Teams → Global variables and secrets**, group `hicoach_app_config`.
8. What you should see: nothing, until something goes wrong. Then a line under **Issues** in Sentry, and an
   email from Sentry the first time each kind of error happens. Send Claude the line's title and the place in
   the code it names.
9. Before the first store release that has the app's DSN in it, both stores ask about it:
   - App Store Connect → **Apps → HiCoach → App Privacy → Data Types → Edit**: tick **Crash Data** (under
     "Diagnostics"), **Save**. Used for **App Functionality**; linked to the user's identity: **No**; used for
     tracking: **No**. **Save**. Press **Publish** when you do for the other answers (O, step 4).
   - Play Console → HiCoach → **Monitor and improve → Policy and programs → App content → Data safety → Manage**, after O, step 3b:
     under "App info and performance" tick **Crash logs**: collected, not shared, needed for **App functionality** and
     **Analytics** (Play's word for finding faults). **Save**, then **Submit**.

To switch it off: delete the GitHub variable and run the Staging workflow again; for the app, delete the
Codemagic variable and make a new build.

### O. The store release of v2 (about 1 hour of forms, then the stores' reviews)

Do this once the live v2 server is up (`docs/deploy/live.md`, steps 1 to 10), before cutover night: the plan is to send v2 to both stores early and
hold its release until that night (`docs/requirements.md`, "Cutover plan"). Apple's rules were read on Apple's
own site on 23 Dec 2026. App Store Connect and Play Console need a sign-in, so **no button or page name in this
section was checked on the screen**. Most of Apple's names are from its help pages, opened that day. Google's menus were compared with
extracts of its help pages, which are blocked from Claude's machine. If a name isn't there, send Claude a screenshot.

What has to be true first. Each is Claude's to build or yours to decide, not a form:

- The build you send talks to the **live** server: `API_BASE_URL` in Codemagic's group `hicoach_app_config` is
  the live address, not the test site's. The Google, Apple and Firebase values there must be the live ones too. Claude changes
  these when you say that the live server is up.
- The live server stays on during the review. Apple's reviewer signs in to it.
- The two sign-ins for the reviewers are on the live server (item 3).
- A, "A test build on your phones", went well, with the new app icon and name showing.

**What to paste is ready**, as drafts to read and change first, in the folder `docs/deploy/store/`. Each step below names
its file. `guidelines.md` there compares the app with both stores' rules. Two things could get the app refused at once: the
list of offensive words isn't on the live server yet, and the privacy policy doesn't say how long data is kept or how to
be deleted. Step 9 has you check both.

**The order**

1. Tell Claude "start the store build", or start it yourself (A, steps 1 to 3).
2. The build number needs nothing from you: Codemagic takes the higher of the two stores' latest numbers and
   adds 1. The version is 2.0.0, above v1's 1.1.3. If a 2.0.0 was ever released to the public, ask Claude to
   raise it first: the App Store doesn't take the same version twice.
   Every later release needs a higher version too, and Claude raises it: `releases.md`, "Each store release".
3. **The reviewers' sign-ins.** Both stores need an email and password that work, because a person can't see the
   app without signing in, and new people can only join with Google or Apple. One is a coach with a few lessons
   and a package on sale; the other is a student with those lessons and a chat with that coach. A command makes
   both (`bin/rails reviewers:reset`, built 23 Dec 2026). It has run only on Claude's own machine, never on a server.
   - Think of two different passwords, 8 characters or more, used nowhere else, and keep them where you keep
     HiCoach's other passwords. Never put them in a chat or in the code.
   - Tell Claude when the live server is up. The command reads the passwords from Google Cloud's Secret Manager
     (`REVIEW_COACH_PASSWORD` and `REVIEW_STUDENT_PASSWORD`), and the names there depend on how the live server is
     set up: the paste is in `docs/deploy/live.md`, step 8.
   - The sign-ins it makes are `coach@app-review.example` (Coach Sample) and `student@app-review.example` (Student
     Sample). Nobody can own an address that ends in `.example`, and HiCoach never emails these two. The coach isn't
     in Find a coach; someone who has the address of the coach's page can still open it.
   - Run it again before each review: it puts both back as new, with lessons around that day. It must run again after
     the move on cutover night, because the move starts from an empty v2 (`docs/deploy/cutover.md`, step 9).
   - It stops and changes nothing if a real card or payment, or another person, is on either sign-in.
   Then type them into the two store pages:
   - App Store Connect → HiCoach → the 2.0.0 version → **App Review Information**: paste each field from
     `store/reviewer-notes.md`, "Apple". Type the two passwords there yourself. If the left column has no 2.0.0, press **+** beside
     **iOS App**, type `2.0.0` and press **Create**.
   - Play Console: first do 3b. Then HiCoach → **Monitor and improve → Policy and programs → App content → App access**: the same
     file, "Google: App access".

   **3b. Turn on Managed publishing before you change anything else on Google Play.** Play Console → HiCoach → **Publishing
   overview** → **Managed publishing**. With it on, Google keeps the new texts, pictures and answers until you publish them.
   Without it they go on the page of today's HiCoach as soon as Google has looked at them.
4. **App Privacy** (App Store Connect → HiCoach → **App Privacy → Data Types → Edit**): tick what
   `store/privacy-forms.md`, "Apple", says, group by group. Read its "Questions for Joshua" first. The answers
   there today are v1's. **Save, but don't press Publish:** it changes the page of today's HiCoach at once. When you may press it is
   the second of the "Two questions about the old app", at the top. If Apple won't take the app without it, tell Claude.
   Apple's help page doesn't say how long saved answers stay there unpublished: look again the next day.
5. **Data safety** (Play Console → **Monitor and improve → Policy and programs → App content → Data safety → Manage**): the
   same file, "Google". The web address for deleting an account, `https://hicoach.app/account/close`, works only once v2 is live on hicoach.app, so don't
   save it earlier.
6. **Age rating**: App Store Connect → HiCoach → **App Information**, under **Age Ratings** → **Edit** (or **Set Up Age Ratings**), and
   Play Console → **Monitor and improve → Policy and programs → App content → Content ratings** and **Target audience and
   content**. Answer from `store/age-forms.md`.
7. **Encryption** (App Store Connect may show "Missing compliance" beside a build, in **TestFlight**): press
   **Manage** and answer. It is a declaration to Apple, so it is yours. The facts: HiCoach has no encryption of its
   own making. It uses https, and the phone's own locked storage for the sign-in. The card screens are
   Airwallex's. If you answered this for v1 the same facts applied. Tell Claude the answer and it can go into the
   app, so Apple stops asking for each build.
8. **Pictures and words.** The store pictures are still v1's, and they have to show v2. The new ones are in
   `store/pictures/`, a folder for each size, made from the app in a browser with made-up people. Compare them with your
   phone before you send them. Ask Claude for new ones after a change to a screen they show.
   - App Store Connect → the 2.0.0 version → **Previews and Screenshots**: the folders `iphone-6.3-inch`,
     `iphone-6.9-inch` and `ipad-13-inch`. From April 2027 Apple also asks for iPhone Duo pictures with apps built with its
     newest tools.
   - Play Console → **Grow users → Store presence → Main store listing**: `android-phone`, `android-tablet` (in both the 7-inch and
     the 10-inch box), `google-feature-graphic.png` and `google-icon.png`. Google takes 8 pictures in each box at most, so
     leave out `student-4` and `coach-4`.
   - The words, field by field: `store/texts.md`. Read "Before you paste" at its top.
9. **Send both, and hold the release.** First check three things, because the reviewers will look for them:
   - The list of offensive words is on the live server (`docs/deploy/live.md`, `live-blocked-words`). `live.md` says it can
     wait; for the stores' review it can't. The list never goes in the repository, which is public.
   - The privacy policy on `hicoach.app/privacy` says how long data is kept and how to be deleted.
   - A real coach shows in Find a coach, or the reviewer finds it empty. A coach who joins before cutover night is deleted
     that night, when the server is emptied for the move, and has to join again (`docs/deploy/live.md`). So pick someone you
     can tell. If nobody is listed, the notes already send the reviewer to "Your coach" on Home instead.

   Then:
   - App Store Connect → HiCoach → the 2.0.0 version. Under **Build**, choose the build from item 1. Under **App Store Version
     Release**, choose **Manually release this version**, or Apple releases it by itself. Then **Add for Review** and **Submit for
     Review**. What you should see: "Waiting for Review".
   - Play Console → HiCoach: check that **Managed publishing** is on (3b). Then **Test and release → Testing → Internal testing** → the
     release → **Promote release → Production**, and send it for review. If it complains about the
     advertising ID permission, press **Release without permission** (section 7 below says why).
10. **Cutover night**, only after "Go" (`docs/deploy/cutover.md`, step 9): App Store Connect → the version, which says "Pending
    Developer Release" → **Release This Version** → **Confirm**; Play Console → **Publishing overview →
    Publish changes**. A release can take some hours to reach every phone.
11. Then section 7 below: the advertising ID and location answers.

### P. Ending Sign in with Apple when an account closes: Apple's key (15 minutes, before the store release)

When someone who signs in with Apple closes their account, Apple wants HiCoach to end that sign-in on Apple's side
too, so HiCoach leaves the list of apps on their Apple Account. The code for it is in place and switched off: it
needs a key that only you can make. Until then an account closes as it does today.

The steps were read on Apple's help pages on 23 Dec 2026. The names marked * are from memory: Apple's own pages
need your sign-in, so **no screen in this section was opened from here**. If a button isn't there, send Claude a
screenshot (never one that shows the key).

Before you start, two things:

- Tell Claude "add the lines for Apple's key". It adds them to `.github/workflows/staging.yml`, where they aren't yet (23 Dec 2026).
  Without them the key is stored and never used.
- While it is on, HiCoach keeps a token from Apple, scrambled, for each person who signs in with Apple, until they
  close their account. `docs/data-retention.md` doesn't list it yet, and its words are yours to agree: that is Q9. Answer it first.

1. Open `https://developer.apple.com/account` and sign in as the Account Holder or an Admin.
2. **Membership details**\*: copy the **Team ID** (10 letters and numbers) into a note.
3. **Certificates, Identifiers & Profiles → Keys** in the left column. If a key with Sign in with Apple is already
   listed, leave it: the live app may use it. Apple allows two for one app. If there are two, stop and tell Claude.
4. Press **+** near the top left, beside "Keys". **Key Name**: `HiCoach sign in`. Tick **Sign in with Apple**, press **Configure**\*
   beside it, choose the app `com.app.hiCoach` as the **Primary App ID**\*, and press **Save**\*.
5. Press **Continue**, check the page, then **Confirm**.
6. Copy the **Key ID** (10 letters and numbers) into the note. Press **Download**, then **Done**. The file is called
   `AuthKey_` and the Key ID, ending `.p8`. **Apple gives it once only.** Keep it where you keep HiCoach's other
   keys. Never put it in a chat, an email or the repository.
7. **Identifiers**, then **Services IDs**\* in the list at the top right: open HiCoach's Services ID, press
   **Configure** beside Sign in with Apple, and check that its Primary App ID is `com.app.hiCoach`. If it is another,
   tell Claude before changing it: the website's Apple sign-in depends on it.
8. Store the three values in Google Cloud, for the test site. Open Cloud Shell (`https://shell.cloud.google.com`),
   press the three dots at the top right → **Upload**\*, and choose the `.p8` file. Then paste this and press Enter:

   ```sh
   (
   PROJECT=hicoach-app
   RUN_SA=hicoach-staging-run@$PROJECT.iam.gserviceaccount.com
   cd ~ || exit
   set -- AuthKey_*.p8
   if [ $# -ne 1 ] || [ ! -f "$1" ]; then echo "STOPPED, nothing stored: upload one AuthKey_....p8 file first."; exit; fi
   KEY_FILE=$1; KEY_ID=${KEY_FILE#AuthKey_}; KEY_ID=${KEY_ID%.p8}
   read -r -p "Paste the Team ID and press Enter: " TEAM_ID
   case "$TEAM_ID" in ??????????) ;; *) echo "STOPPED, nothing stored: a Team ID is 10 letters and numbers."; exit ;; esac
   keep() {
     gcloud secrets describe "$1" --project=$PROJECT > /dev/null 2>&1 ||
       gcloud secrets create "$1" --project=$PROJECT --replication-policy=automatic
     gcloud secrets versions add "$1" --project=$PROJECT --data-file=- &&
     gcloud secrets add-iam-policy-binding "$1" --project=$PROJECT --member="serviceAccount:$RUN_SA" \
       --role=roles/secretmanager.secretAccessor > /dev/null
   }
   printf %s "$TEAM_ID" | keep staging-apple-team-id &&
   printf %s "$KEY_ID" | keep staging-apple-sign-in-key-id &&
   keep staging-apple-sign-in-key < "$KEY_FILE" &&
   rm "$KEY_FILE" && echo "ALL STORED."
   )
   ```

   It ends with "ALL STORED." and deletes the copy in Cloud Shell. Anything else: show Claude the message.
9. In GitHub, HiCoach-v2 → **Settings → Secrets and variables → Actions → Variables → New repository variable**,
   name `STAGING_APPLE_SIGN_IN_KEY`, value `1`. Then **Actions → Staging → Run workflow**.
10. Try it on the test site with an Apple sign-in you don't need: sign in with Apple, wait a minute, then close the
    account (**Account → Close your account**). On the iPhone, **Settings →** your name **→ Sign in with Apple**\*
    should no longer list HiCoach.

Tell Claude when it works. The live server needs the same three values under its own names, before the store release.

Who it reaches: people who sign in with Apple after the key is set, from an app version that has this. Someone who
last signed in before that has nothing HiCoach can end; they can take HiCoach off the list themselves, in the same
place on their iPhone.

To switch it off: delete the GitHub variable and run the Staging workflow again. Accounts then close as today.

## The older list (16 Dec 2026)

Kept for its clicks, in case something has to be done again. Steps 0 to 3b are done, and 1c is only for when Play asks. Step 4 is E above, and what is left of step 5 is J.

## 0. AWS: switch the rehearsal key back on (2 minutes)

Done 17 Dec 2026: the second copy was loaded, and the key is inactive again. Next time, the same steps.

AWS console → IAM → Users → `hicoach-rehearsal-claude` → Security credentials → Access keys. If the key shows
**Inactive**: Actions → **Activate**. If there is no key, make one (`docs/migration/rehearsal-aws-steps.md`,
part 1, steps 1.19 to 1.22) and put its two values in the Claude environment "HiCoach Testing" (step 2 of
that page). Then tell Claude: it starts a session there, looks at v1's settings without changing anything,
and waits for your "go" in that session. After the load, step 10 makes the key inactive again.

## 1. Apple developer account: four ticks (5 minutes)

Done 16 Dec 2026.

developer.apple.com → Account → Certificates, IDs & Profiles → Identifiers → `com.app.hiCoach`. Tick
**Sign In with Apple**, **Associated Domains**, **Push Notifications** and **Time Sensitive Notifications**
(some may already be on), then **Save**, and confirm the dialog about profiles.

Unblocks the iPhone test build: the app asks for all four, and Apple refuses to sign it until the App ID
has them. Then tell Claude; it starts the build. (Claude's test build of 16 Dec 2026: everything passed,
the Android build included, up to "Build iOS app (IPA)", which failed after signing was set up, as on 14 Dec.
Codemagic keeps no logs or files of a failed build that its API can read, so the cause is inferred: the
signing profile comes from the App ID, and Associated Domains and Time Sensitive Notifications were added
to the app after the App ID was last changed.)

## 1b. Renew the signing profile Codemagic keeps (5 minutes)

Done by 18 Dec 2026: Codemagic builds 9 and 11 both made the signed iPhone app. Do it again only if a build says the profile
"doesn't include" something, or can't find a profile. The profile also ends by itself after a year.

Found 16 Dec 2026 from the iOS build's log: `Provisioning profile "hicoach_app_store_profile" doesn't include
the Time Sensitive Notifications capability`. The profile was made before the ticks in step 1.

1. developer.apple.com → Certificates, IDs & Profiles → **Profiles** → `hicoach_app_store_profile` (it now shows
   Invalid) → **Edit** → **Save** → **Download**.
2. Codemagic → Teams → **Code signing identities** → **iOS provisioning profiles**: delete the old
   `hicoach_app_store_profile` and upload the downloaded file with the same reference name (or press **Fetch
   profiles**, which gets it from Apple through the App Store Connect key).

Then start the build again (section A above).

## 1c. Google Play: the full-screen notice declaration (5 minutes)

Found 16 Dec 2026: the first Android upload reached Google Play, then Play refused the internal release:
"You must let us know whether your app uses any full-screen intent permissions". Play Console → HiCoach →
**Monitor and improve → Policy and programs → App content → Full-screen intent**: say the app uses it for the coach's lesson-request alarm,
and that HiCoach is not a calling or alarm-clock app. On Android 14 and later the coach is then asked to allow
the alarm.

18 Dec 2026: Joshua uploaded that same bundle (2.0.0, version code 25) by hand and released it to internal
testers; Play took it without asking for this declaration, and App content had no full-screen form to fill.
If a later Codemagic upload is refused with the same words again, the form should then be under App content
→ Need attention.

## 2. Firebase: six values into Codemagic (10 minutes)

Done 16 Dec 2026.

Firebase console → the project the live app uses → gear → **Project settings**.
- **General**: copy **Project ID** and **Project number**.
- Same page, **Your apps**: the Android app `com.app.hiCoach` and the iPhone app `com.app.hiCoach` each show an
  **App ID**. Each app's config file (google-services.json / GoogleService-Info.plist) shows its **API key**
  (`current_key` / `API_KEY`). Copy the values only; don't upload the files anywhere.

In Codemagic → Teams → Global variables and secrets → group `hicoach_app_config`, add
`FIREBASE_PROJECT_ID`, `FIREBASE_SENDER_ID` (the project number), `FIREBASE_ANDROID_API_KEY`,
`FIREBASE_ANDROID_APP_ID`, `FIREBASE_IOS_API_KEY`, `FIREBASE_IOS_APP_ID`. These are not secret (they ship
inside every copy of the app), so you can instead paste the six values to Claude and it adds them.

While you are in **Project settings → Cloud Messaging**: under Apple app configuration, if there is an
**APNs Authentication Key**, nothing to do. If there is only a certificate, or nothing, make a key in the
Apple developer account (Keys → +, tick Apple Push Notifications service) and upload it here.

Unblocks push notifications on the test build.

## 3. Google Cloud: one paste in Cloud Shell (5 minutes)

Done 16 Dec 2026.

console.cloud.google.com, project `hicoach-app`, the **>_** button at the top right. Paste this and press
Enter. It asks for the Firebase Project ID from step 2.

```sh
PROJECT=hicoach-app
REGION=asia-southeast1
BUCKET=hicoach-staging-media
RUN_SA=hicoach-staging-run@$PROJECT.iam.gserviceaccount.com
gcloud config set project $PROJECT
read -r -p "Paste the Firebase Project ID and press Enter: " FCM_PROJECT

# Photo and video uploads on the test site (staging.md, step 5)
gcloud services enable storage.googleapis.com iamcredentials.googleapis.com
gcloud storage buckets create gs://$BUCKET --location=$REGION --uniform-bucket-level-access --public-access-prevention
cat > /tmp/cors.json <<'JSON'
[{"origin": ["https://coach.hicoach.app", "https://hicoach-coach.web.app",
              "https://hicoach-backend-staging-139369729295.asia-southeast1.run.app"],
  "method": ["PUT", "GET"],
  "responseHeader": ["Content-Type", "x-goog-content-length-range", "x-goog-if-generation-match"],
  "maxAgeSeconds": 3600}]
JSON
gcloud storage buckets update gs://$BUCKET --cors-file=/tmp/cors.json
gcloud storage buckets add-iam-policy-binding gs://$BUCKET --member=serviceAccount:$RUN_SA --role=roles/storage.objectAdmin
gcloud iam service-accounts add-iam-policy-binding $RUN_SA --member=serviceAccount:$RUN_SA --role=roles/iam.serviceAccountTokenCreator

# Push from the test site through Firebase (staging.md, step 12)
gcloud services enable fcm.googleapis.com --project "$FCM_PROJECT"
gcloud services enable fcm.googleapis.com --project $PROJECT
gcloud projects add-iam-policy-binding "$FCM_PROJECT" --member="serviceAccount:$RUN_SA" \
  --role=roles/firebasecloudmessaging.admin --condition=None

# Google Calendar (staging.md, step 11, part 1)
gcloud services enable calendar-json.googleapis.com

echo "Done. Bucket: $BUCKET  Firebase project: $FCM_PROJECT"
```

If it says the bucket name is taken, the bucket may already exist from an earlier try: that is fine.

Then GitHub (Claude can't set these: GitHub refuses it this way): HiCoach-v2 → Settings → Secrets and
variables → Actions → **Variables** tab → New repository variable, twice:
- `STAGING_MEDIA_BUCKET` = `hicoach-staging-media`
- `STAGING_FCM_PROJECT` = the Firebase Project ID

Then Actions → Staging → Run workflow. Unblocks photo and video uploads (issue #252) and the test site's
pushes reaching Firebase.

## 3b. Sign-in with Google and Apple: the client ids (20 minutes)

Done for the test site: its run of 23 Dec 2026 had all four. Whether Codemagic has the five of item 3 isn't written down. Claude can
look, in a session that runs in the Default environment. The rest is for the record.

Checked on 16 Dec 2026: none was set anywhere for v2. The test site's student pages show no Google button, the
admin panel says "GOOGLE_WEB_CLIENT_ID is missing", and the coach web app was built with no Google or Apple
id. Without them, only email and password sign-in works, on the test site and in the test build.

1. `docs/deploy/staging.md`, step 4: the Google web client and the Apple Services ID.
2. Also in Google Cloud → Credentials → Create credentials → OAuth client ID: an **iOS** client for bundle ID
   `com.app.hiCoach` (or the existing one the live app uses). It shows a **Client ID** and an **iOS URL
   scheme** (the reversed client id).
3. These ids are not secret. Paste them to Claude (the web client id, the iOS client id and its URL scheme,
   the Services ID) and it fills the Codemagic group (`GOOGLE_CLIENT_ID`, `GOOGLE_IOS_CLIENT_ID`,
   `GOOGLE_REVERSED_CLIENT_ID`, `APPLE_SERVICE_ID`, `APPLE_REDIRECT_URI`). The four GitHub variables in
   step 4 of `staging.md` stay yours to add.

## 4. Google Calendar's key (15 minutes)

Not done. Follow E above, which has the same steps.

`docs/deploy/staging.md`, step 11, items 2 to 4 (the API was switched on by step 3 above), then its Cloud
Shell block, then the GitHub variable `STAGING_GOOGLE_CALENDAR` = `1`. After it, connect one Google account
of yours once in the coach app (Settings → Google Calendar → Connect) and once on hicoach.app/account/calendar:
Google's sign-in can't be done by Claude. When that works, submit the app in Google Auth Platform →
Verification centre (Claude writes the reasons and the video script; ask).

## 5. Airwallex (20 minutes, plus emails)

- Done (D above). The webhook: `docs/deploy/staging.md`, step 9 (the Airwallex sandbox page, then a Cloud Shell paste, then
  the GitHub variable `STAGING_AIRWALLEX_WEBHOOK` = `1`).
- Emails to Airwallex, before real payments: J above. They are written, in `docs/deploy/airwallex-emails.md`.

## 6. On the test build, once it is on your phones

The tries are in the roadmap, "The tries on a test build", the most important first.

## 7. Before and after the first store release with v2

- The forms, the reviewers' sign-ins and holding the release are in section O above.
- Only if Play asks (G above): the full-screen notice declaration.
- Once v2 has replaced v1 in production on Google Play: Play Console → App content → **Advertising ID**:
  change the answer to **No**. The "Yes" saved on 26 Sep 2025 is v1's; v2 asks for no advertising ID
  permission and has no analytics or ads library (checked in the 2.0.0 bundle, 18 Dec 2026). Until then,
  Play's error that a v2 release lacks the advertising ID permission is skipped with **Release without
  permission** (Play won't save "No" while v1's release is live; seen 19 Dec 2026). So Codemagic uploads
  each Android build as a draft, and Joshua presses Save and publish on Internal testing. When this answer
  becomes "No", set `submit_as_draft` in `codemagic.yaml` back to `false`.
- At the same time: App content → **Location permissions**. The ACCESS_FINE_LOCATION declaration filled on
  18 Dec 2026 is for v1's release; v2 asks for no location permission. Once no active release asks for it,
  check that Play no longer lists it.

## Already done, nothing to do

- The privacy policy's Apple Calendar section: reviewed by Claude in place of the lawyer, your decision of
  16 Dec 2026. It has been on `hicoach.app/privacy` since 18 Dec 2026 (#395).
- The rehearsal copy: made on Google Cloud on 12 Dec, and loaded with a second copy on 17 Dec 2026. The next copy is H.
- The OpenWeather secret: unused; it can stay or be deleted (`docs/deploy/staging.md`, step 6).
