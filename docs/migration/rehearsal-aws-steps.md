# The AWS steps for the rehearsal copy of v1

Written 12 Dec 2026. **Not run.** These steps were written without access to HiCoach's AWS account or
its Google Cloud project. No click and no command on this page has been tried on the real thing. Where
a button's name or a limit could not be checked, the step says "to confirm on screen", and the last
section lists every one of them.

The plan this page carries out is `docs/migration/rehearsal-copy-plan.md`. The Google Cloud side is
`docs/deploy/rehearsal.md`.

## Before you start

| | |
| --- | --- |
| What this does | Makes a temporary copy of v1's database from one of its own snapshots (a saved picture of the database that AWS takes every night), makes one backup file from that copy, locks the file with a key only Google Cloud can open, sends it to Google Cloud, and deletes the temporary copy. |
| What is changed on v1 | Nothing. The live database is not read, not slowed, not restarted and not changed. Its settings and its list of snapshots are looked at. Everything that is created or deleted is new, temporary and named `hicoach-rehearsal-`. |
| How long | Part 1, where Claude does the AWS steps: about 20 minutes of your time the first day to make the login, then 1 to 2 hours in all for a copy, most of it waiting. You are needed twice: to say "go" after Claude has looked, and to run one command within an hour of Claude handing over the download addresses. Part 2, by hand: about 2 hours at the computer with both windows open. |
| Cost | About 10 to 30 US cents for one copy on AWS, and at most about US$1 if a step has to be repeated. These prices are from memory, not read from Amazon's price list today. The bill shows the real figure. |
| What cannot go wrong | A snapshot can only be restored into a new database. AWS has no way to restore over an existing one. The copy is only a database: it can't send an email, charge a card or message anyone, and v1's servers don't know it exists. |
| What can go wrong | A step fails halfway and has to be run again. A temporary thing is left behind and keeps costing, about US$1 to US$2 a day, until it is deleted. The clean-up checklist below is there for that. While the temporary copy exists there is a second copy of real people's data on AWS. In part 1 it has no public address. In part 2 it has one for about an hour, guarded by a new random password and a checked, encrypted connection, with a firewall rule on top. |
| Quiet time | None is needed for v1, at any hour, because the live database is not read. Pick a time when you can stay near the computer. |
| What never goes in a chat | A password, the secret half of an access key, a secret, a name, an email address, a database address, an AWS account number. You send only numbers: sizes, counts, times and versions. One thing in the chat does hold the access key's ID (its public half, not its secret half): the download addresses Claude gives you in part 1. They stop working after one hour and open only encrypted files. You still never paste either half of the key yourself. |

There are two ways to do the AWS side. Part 1 is the one in use since Joshua confirmed it on 12 Dec 2026; part 2 stays as the way to do it without Claude.

- **Part 2, by hand.** This is what Joshua agreed on 12 Dec 2026: "Yes, I'll do the AWS steps with written steps".
- **Part 1, Claude does them with a limited login.** He then asked: "How do we set up the limited login for you?". Confirmed by Joshua on 12 Dec 2026. Claude asked: "Do you agree that, with the limited login, I may create and later delete a temporary copy of the v1 database, one small helper machine with its firewall group, and one temporary storage bucket on your AWS account, all named or labelled "hicoach-rehearsal", at a cost of well under US$1 per copy, while v1's own database, snapshots, settings and files stay untouched?" He answered: "yes".

His yes covers exactly what that question names: a temporary copy, one helper machine with its firewall group and one bucket, all named or labelled `hicoach-rehearsal`, created and deleted again. Anything else on AWS is still not Claude's to change.

---

## Part 1. If Claude does the AWS steps

Confirmed by Joshua on 12 Dec 2026 (his "yes" to the question quoted above). Claude can do nothing on AWS
until the login exists and its two values are in the Claude environment (steps 1 and 2).

### Who does what, in order

1. Joshua makes the limited login on AWS (steps below, about 10 minutes).
2. Joshua puts the login's two values into the Claude cloud environment "HiCoach Testing". Never into a chat or the repository.
3. Joshua runs the Google Cloud script and pastes the public half of the encryption key to Claude (`docs/deploy/rehearsal.md`).
4. Claude looks at AWS, changes nothing, and tells Joshua what it found in numbers.
5. Joshua says "go" when he can be near his computer for the next two hours, because the download addresses in step 7 work for one hour. His yes of 12 Dec already covers making the copy. If what Claude found doesn't fit what he agreed (a copy would cost more than about US$1, or something not named `hicoach-rehearsal` would be needed), Claude says so and waits for a new answer.
6. Claude makes the copy, the locked backup file and the download addresses, and deletes the copy.
7. Claude gives Joshua the download addresses. They work for one hour.
8. Joshua runs `bash rehearsal.sh load` in Google Cloud Shell and pastes the addresses into it.
9. Claude deletes the temporary bucket and checks that nothing temporary is left.
10. Joshua makes the login's key inactive.

### What the login can do

The login's rules are in one file, `docs/migration/rehearsal-aws-login-policy.json`. It holds no secret.
In plain words, the login can:

- Look at settings: the list of databases, snapshots, networks, firewall groups and machines, and the names of encryption keys. It can't read a single row of data that way.
- Restore a snapshot into a new database whose name starts `hicoach-rehearsal-`.
- Change and delete only databases whose names start `hicoach-rehearsal-`.
- Start a small helper machine. It must carry the label `Project=hicoach-rehearsal`, be one of three small sizes, run Amazon's own system image, and sit behind a firewall group that carries the same label.
- Make a new firewall group, and change or delete only firewall groups that carry that label.
- Make, fill, read and delete only buckets (private folders for files) whose names start `hicoach-rehearsal-`.

The login cannot:

- Change, stop, restart or delete v1's own database.
- Delete, copy or share v1's snapshots.
- Change v1's firewall groups.
- Read or write v1's buckets, where the photos and videos are.
- Make other logins or keys, or see the bill.
- Do anything at all from 15 Jan 2027, 8:00 am Singapore time. The policy switches itself off then.

The policy limits what kind of thing the login can make and how it is named and labelled. It does not
limit how many. Claude makes one of each.

**The risk, plainly.** Whoever holds this key can make a full copy of v1's database and read it. That is
the purpose of the key, and it is also the harm it could do in the wrong hands. So:

- The key is made inactive between rehearsals (step 10). An inactive key does nothing.
- The login is deleted after cutover.
- A variable in a Claude cloud environment can be read by every Claude session that uses that environment and by any command run in one. Keep "HiCoach Testing" for HiCoach work only.

### Step 1. Make the login (Joshua, about 10 minutes)

The names of buttons on AWS's pages change from time to time. Every label below is to confirm on
screen. If a page looks different from what a step says, stop and tell Claude what you see.

**1.1** Sign in to the AWS console with your own administrator account.

What you should see: the AWS home page, with a search box at the top.

**1.2** Type `IAM` in the search box and open "IAM".

What you should see: a page headed "IAM Dashboard", with a menu on the left.

**1.3** In the left menu, click "Policies".

What you should see: a long list of policies and a "Create policy" button.

**1.4** Click "Create policy".

What you should see: a page headed "Specify permissions" with two choices, "Visual" and "JSON".

**1.5** Click "JSON".

What you should see: a text box holding a few lines that start with `{`.

**1.6** In another tab, open `docs/migration/rehearsal-aws-login-policy.json` on GitHub and copy all of it. GitHub has a "Copy raw file" button at the top right of the file.

What you should see: nothing changes on the page. The text is on your clipboard.

**1.7** Back on AWS, delete everything in the text box and paste.

What you should see: text that starts with `{` and `"Version": "2012-10-17"` and ends with `}`.

**Stop if** the page shows a red error under the box, or says the policy is too long. Tell Claude the words of the message.

**1.8** Click "Next".

What you should see: a page headed "Review and create" with a box for the policy's name.

**1.9** Type the name `hicoach-rehearsal-copy`.

**1.10** Click "Create policy".

What you should see: a green line saying the policy was created.

**1.11** In the left menu, click "Users".

**1.12** Click "Create user".

**1.13** Type the user name `hicoach-rehearsal-claude`.

**Stop if** the box "Provide user access to the AWS Management Console" is ticked. Untick it. This login must not be able to open the AWS website.

**1.14** Click "Next".

What you should see: a page headed "Set permissions" with three choices.

**1.15** Choose "Attach policies directly".

**1.16** Type `hicoach-rehearsal-copy` in the search box under it and tick the one policy that shows.

**Stop if** more than one policy is ticked. Exactly one must be ticked, and it must be `hicoach-rehearsal-copy`. If "AdministratorAccess" or anything else is ticked, untick it.

**1.17** Click "Next", then "Create user".

What you should see: the list of users, with `hicoach-rehearsal-claude` in it.

**1.18** Click the name `hicoach-rehearsal-claude`.

**1.19** Click the "Security credentials" tab.

**1.20** Scroll to "Access keys" and click "Create access key".

What you should see: a list of uses to choose from.

**1.21** Choose "Other", then click "Next".

**1.22** In the description box type `rehearsal copy`, then click "Create access key".

What you should see: a page headed "Retrieve access keys" with two values. "Access key" starts with `AKIA`. "Secret access key" is hidden behind a "Show" link. This is the only time AWS shows the secret.

**Stop if** you are about to paste either value into a chat, an email or a note. They go into one place only, in step 2. Keep this page open until step 2 is done.

### Step 2. Give the two values to Claude's environment (Joshua, 5 minutes)

**2.1** In the Claude app, open a session's cloud environment menu in the title bar, pick "HiCoach Testing" and choose "Edit" (to confirm on screen).

**2.2** Under environment variables, add `HICOACH_V1_AWS_KEY_ID` with the access key as its value.

**2.3** Add `HICOACH_V1_AWS_SECRET` with the secret access key as its value.

**2.4** Save.

What you should see: both names in the environment's list of variables.

**2.5** Back on AWS, click "Done" on the "Retrieve access keys" page.

**2.6** Start a new Claude session and tell Claude the login is ready. A session that was already open doesn't see the new values.

**Stop if** you typed either value anywhere else by mistake. Make the key inactive at once (step 10) and tell Claude. A new key takes two minutes to make.

### Step 3. The Google Cloud side (Joshua, about 30 minutes, mostly waiting)

**3.1** Do "Set-up" in `docs/deploy/rehearsal.md`. It ends by printing the public half of the encryption key and a line that starts "Key check:".

**3.2** Paste the public half to Claude, from the `BEGIN` line to the `END` line. It is not a secret: it can only lock a file.

**3.3** Claude answers with the Key check of what it received.

**Stop if** Claude's Key check differs from the one the script printed. Nothing has been copied yet. Tell Claude.

**3.4** Run `bash rehearsal.sh status` and send Claude the lines under "Numbers for Claude".

### Steps 4 to 7. What Claude does

Claude works from its own session, over AWS's ordinary web connections. It can't open a connection to a
database, so it never sees a row. The backup file is made by a small helper machine inside v1's network
that starts with one script and switches itself off. Claude never signs in to that machine. The file
does not pass through Claude's session: it goes from the helper machine to a temporary bucket, locked,
and from there to Google Cloud.

Claude's steps, for the record:

1. **Look only.** Claude asks AWS who it is signed in as, then reads the settings of the database, its snapshots, its network, the routes out of that network and the firewall groups. It takes a fingerprint of v1's settings to compare at the end.
2. **Report.** Claude tells Joshua in numbers: v1's PostgreSQL version, its storage in GB, its machine size, the time of the newest snapshot, whether the snapshot is encrypted, and whether the plan below fits. Then it waits for "go".
3. **A new firewall group**, `hicoach-rehearsal-tmp`, in v1's network, labelled `Project=hicoach-rehearsal`. One rule: the database port, 5432, from members of the group itself. Nothing from the internet. v1's own firewall groups are not touched.
4. **The temporary copy**, `hicoach-rehearsal-tmp`, restored from the newest snapshot:
   - machine size `db.t3.small`, storage type `gp3`, one zone, no public address, no deletion lock, labelled;
   - v1's own group of subnets, which is read and not changed, and the new firewall group only;
   - no parameter group named, so the copy gets PostgreSQL's plain settings and none of v1's own. A timed job set up inside v1's database settings can't start in the copy.
5. **A new password for the copy only.** Made at random in Claude's shell, never printed, set with one change to the copy. The same change switches off the copy's own backups. v1's password is not known to Claude and not needed.
6. **A temporary bucket**, `hicoach-rehearsal-` and a random ending, in Singapore, private, with AWS's default encryption and a rule that deletes anything in it after 1 day. Claude reads the bucket's "block public access" setting to see that it is on, which is AWS's default for a new bucket. The login can't change that setting.
7. **Upload addresses.** About 20 addresses for parts of the file and one for `status.txt`, each good for 12 hours, each for one file name. They are made with Amazon's Python library, boto3, on the regional address `s3.ap-southeast-1.amazonaws.com`, because a new bucket's general address can misdirect for its first hours.
8. **The helper machine.** One `t3.small` running the standard Amazon Linux 2023 image, with a 30 GB disk, in a part of v1's network that has a public address or a confirmed route to S3. It gets the rehearsal firewall group only, no key pair, no role, and the label on both the machine and its disk. It is set to delete itself when it shuts down. Its start-up script:
   - stops at the first error (`set -euo pipefail`) and never echoes its commands (no `set -x`), so no password reaches a log;
   - shuts the machine down when it ends, however it ends (a `trap`), and sets a hard limit of 4 hours at its start (`shutdown -h +240`);
   - installs a `pg_dump` that is at least as new as v1's PostgreSQL and no newer than the `pg_restore` in Google Cloud Shell;
   - gives the password to `pg_dump` through `PGPASSWORD`, not on the command line;
   - swaps Amazon Linux 2023's `gnupg2-minimal` for `gnupg2-full` (`dnf swap`), because the minimal one refuses `--trust-model` (seen 17 Dec 2026: the first helper machine stopped there);
   - runs `pg_dump --format=custom --no-owner --no-acl`, locks the output with the public key (`gpg --batch --yes --trust-model always --compress-algo none --recipient-file`), and cuts it into parts of 4 GB (`split -b 4G --filter`);
   - writes each part to a temporary file, notes its size and fingerprint, uploads it with `curl -sS --fail -T`, and deletes it. S3 refuses an upload sent straight from a pipe with no length, and one upload can be 5 GB at most;
   - uploads `status.txt` last. It lists how each command ended and each part's size and fingerprint.
   The start-up script holds the copy's temporary password and the upload addresses. Both stop working when the copy and the bucket are gone. A start-up script can be 16 KB at most, and about 21 addresses take more than half of that, so it is kept short or sent compressed.
9. **Watch.** Claude reads the machine's progress lines, which hold no data, and checks each part's size in the bucket against `status.txt`.
10. **Delete.** The helper machine if it is still there. The temporary copy, with no last snapshot and with its own backups. Then the firewall group: AWS refuses that for a few minutes while the copy's network connections are released, so Claude retries until it goes. Claude then checks that no backup and no snapshot of the copy is left.
11. **Check v1.** v1's settings fingerprint and the number of databases are the same as in step 1.
12. **Download addresses.** One for each part and one for `status.txt`, each good for 1 hour. Claude gives them to Joshua in the chat. Each address holds the access key's ID, not its secret half. What they lead to is locked, and only the private key in Google Secret Manager opens it. They stop working after the hour, or sooner if the key is made inactive.

### What the status file must say

`bash rehearsal.sh load` reads these lines from `status.txt` and ignores any other:

```
exit <step> <code>
part <file name> <bytes> <sha256>
```

- There is at least one `exit` line, and every code is `0`. Anything else means the copy did not end cleanly, and `load` stops before it downloads a part.
- There is one `part` line for each part, in the order the parts are joined.
- The number of `part` lines equals the number of part addresses pasted.
- A file name is made of letters, digits, dots, underscores and hyphens. The last piece of each address, before the `?`, is the file name in its `part` line.
- The status file's own address ends in `status.txt`.
- Every address starts `https://` and its host ends `.amazonaws.com`.

`load` checks each part's size and fingerprint after it has arrived in the private Google bucket, before
anything is opened.

### Step 8. Load the copy (Joshua, 10 to 30 minutes)

**8.1** When Claude gives you the addresses, open Google Cloud Shell and run:

```sh
bash rehearsal.sh load
```

What you should see: "If Claude gave you a block of download addresses: paste all of it at once".

**8.2** Paste the whole block Claude gave you. It doesn't show. Press Enter until it moves on. Claude gives the addresses as a block of short lines of letters and digits, like the key block in step 3: a long web address copied out of a chat can arrive changed, and short plain lines don't.

What you should see: "16 line(s) received", with your own number, counting up as the lines land, then "Got 4 address(es)", with your own number, then one line for each part: "Part 1 of 3 arrived and matches its fingerprint." The script turns the block back into the addresses, takes each one out and drops anything else, so a stray key does no harm. If part of an address is missing it stops before Amazon is asked for anything and prints a "What arrived:" line of numbers only (how many characters, how many address starts and so on) for Claude.

**8.3** Wait. Keep the window open.

What you should see: "Cloud SQL is loading it. A big copy can take an hour." Press Enter now and then so the window stays open. At the end: "Loaded. These are counts only; send them to Claude", then "Tables:", "Rows in all:" and one line for each table with a number.

**Stop if** a line starts `STOPPED:`. It says what to do. Send Claude that one line and nothing else on the screen. The line holds only the kind of error. Google keeps Cloud SQL's full message inside the project, where it can quote a row; who can read it is in `docs/deploy/rehearsal.md`, "Loading a copy of v1".

- If it says the addresses ran out, ask Claude for new ones.
- If it says an address changed on the way, or that part of one is missing, copy the block again with the copy button, run `load` again, and send Claude the `STOPPED:` line with its "What arrived:" numbers. On 12 Dec 2026 the first real tries stopped this way, first with Amazon's 403 and then with "only 0 came through whole": the addresses worked from Claude's side, and the long lines copied out of the chat did not arrive as they were sent. The block of short lines came from that.
- If it says Cloud SQL couldn't load the file, the copy may be half filled. Don't use it. Running `load` again empties it and starts over.
- If it says Cloud SQL is still loading from an earlier load, or the window closed while it was loading, wait 10 minutes and run `load` again.

**8.4** Copy the lines from "Tables:" to "Time taken:" and send them to Claude.

### Step 9. Claude deletes the bucket

Claude deletes the parts and the temporary bucket, and lists what is left under the label and the name
`hicoach-rehearsal-`. The answer must be nothing.

### Step 10. Make the key inactive (Joshua, 2 minutes)

Do this only after `load` has finished. The download addresses are signed with the key and stop working
the moment it is inactive.

**10.1** In the AWS console, open IAM, then "Users", then `hicoach-rehearsal-claude`.

**10.2** Click "Security credentials" and scroll to "Access keys".

**10.3** Click "Actions" beside the key, then "Deactivate", and confirm.

What you should see: the key's status reads "Inactive".

For the next rehearsal, the same menu has "Activate". The environment's two values stay as they are.

### After cutover

1. In IAM, "Users": tick `hicoach-rehearsal-claude`, click "Delete" and type its name to confirm.
2. In IAM, "Policies": find `hicoach-rehearsal-copy`, click "Delete" and confirm.
3. In the Claude environment "HiCoach Testing": remove `HICOACH_V1_AWS_KEY_ID` and `HICOACH_V1_AWS_SECRET`.

### Look with your own eyes

After any copy, made either way, these pages in the AWS console show whether anything is left. Set
the region at the top right to "Asia Pacific (Singapore)".

| Where | What you should see |
| --- | --- |
| RDS, "Databases" | Only the databases that were there before. None whose name starts `hicoach-rehearsal-`. The live one says "Available". |
| RDS, "Snapshots" and "Automated backups" | Nothing whose name holds `hicoach-rehearsal-`. |
| EC2, "Instances" | No machine labelled `hicoach-rehearsal`, or one that says "Terminated". A terminated machine stays on the list for about an hour and costs nothing. |
| EC2, "Security Groups" | None named `hicoach-rehearsal-tmp` or `hicoach-rehearsal-temp`. |
| S3, "Buckets" | None whose name starts `hicoach-rehearsal-`. |

**Stop if** any of them shows something. Tell Claude which row. Don't delete anything by hand unless its
name starts `hicoach-rehearsal-`.

---

## Part 2. By hand

Agreed by Joshua on 12 Dec 2026: "Yes, I'll do the AWS steps with written steps". You do the job yourself
in AWS CloudShell, a command window inside the AWS website, with one script:
`deploy/rehearsal/aws-by-hand.sh`. You are signed in as yourself, so no extra login is made.

One thing differs from part 1. The temporary copy gets a public address for about an hour, so that
CloudShell can reach it. Its firewall lets in the one internet address your CloudShell uses, and only
while the backup file is made. Other people's CloudShell windows may share that address, so the firewall
rule is not what keeps the copy shut. Two things do: the password is a new random one that is never
shown, and the connection is encrypted and checks that the other end is Amazon's database. `dump` takes
the firewall rule back when it ends or stops with a `STOPPED:` line. It can't do that if CloudShell
closes the session while `dump` is running. Then the rule stays until you run `cleanup` (step 13), which
deletes the firewall group and the copy.

The script works for a database of up to 3,000 MB. A bigger one doesn't fit in CloudShell's storage, and
the script says so before it makes the file.

Every command that creates, changes or deletes names `hicoach-rehearsal-temp` and nothing else.

### Before you start

- The Google Cloud side is set up (`docs/deploy/rehearsal.md`, "Set-up").
- You have about 2 hours and can keep two browser tabs open: AWS and Google Cloud.
- CloudShell ends a session that is left alone. AWS's page on CloudShell's limits says: after 20 to 30 minutes without a key press or a click, and a running program does not count as activity. That was read through a web search; AWS's page itself could not be opened from where this was written. So while `restore`, `dump` or `cleanup` runs, keep the AWS tab in front and press Enter in the window every 5 minutes or so.
- If the session is lost anyway, open CloudShell again. The script and its notes are in your CloudShell home folder, which is kept between sessions (from memory, to confirm on screen). After a lost `restore`, run `restore` again: it says if the copy is there already. After a lost `dump` or `cleanup`, run `bash aws-by-hand.sh cleanup` (step 13): it takes away the firewall rule, the copy and everything made for it. To try again afterwards, start from step 7.

### The steps

**1.** Sign in to the AWS console with your own account.

**2.** At the top right, set the region to "Asia Pacific (Singapore) ap-southeast-1".

What you should see: "Singapore" at the top right.

**3.** Click the CloudShell icon in the top bar, a small `>_`, or type `CloudShell` in the search box.

What you should see: after up to a minute, a dark window at the bottom with a line ending in `$`.

**4.** Paste this line and press Enter. It fetches the script.

```sh
curl -fsSL https://raw.githubusercontent.com/HiCoach-Pte-Ltd/HiCoach-v2/main/deploy/rehearsal/aws-by-hand.sh -o aws-by-hand.sh
```

What you should see: nothing, and a new line ending in `$`.

**Stop if** it prints a line with `404` or `curl:`. The script isn't on the main branch yet. Tell Claude.

**5.** Paste this line and press Enter. It only looks.

```sh
bash aws-by-hand.sh look
```

What you should see: "Looking only. Nothing is created or changed", a few lines about the live database, then "Numbers for Claude" and a last line "Look found nothing in the way."

**Stop if** a line starts `STOPPED:`. Do what it says. If it says there are several PostgreSQL databases, tell Claude the number and wait.

**6.** Send Claude the four lines under "Numbers for Claude". Wait for Claude's "go".

**7.** Paste this line and press Enter. It makes the temporary copy.

```sh
bash aws-by-hand.sh restore
```

What you should see: "AWS is building it. This takes 10 to 30 minutes." and, at the end, "The temporary copy is ready: available."

While it waits it prints "Still building, 5 minutes so far..." every 5 minutes. If the copy is not ready after 45 minutes, the script stops by itself with a `STOPPED:` line.

**Stop if** a line starts `STOPPED:`. Run step 13, the clean-up, and tell Claude the line.

**8.** In the Google Cloud tab, in Cloud Shell, run:

```sh
bash rehearsal.sh link
```

What you should see: one long line of about 2,000 characters that starts `HICOACH1.`, and a line "Key check:" followed by 40 letters and digits.

If a file from an earlier try is still in the bucket, it says so first and asks before deleting it. Type `replace` to delete that file and get a new line. Type anything else to keep it; then no line is made.

**9.** Copy the whole `HICOACH1.` line. Leave the Google tab open so you can still read the Key check.

**10.** In the AWS tab, paste this line and press Enter.

```sh
bash aws-by-hand.sh dump
```

What you should see: "Paste the line from Google Cloud Shell that starts HICOACH1. and press Enter. It doesn't show."

**11.** Paste the `HICOACH1.` line and press Enter.

What you should see: a line "Key check:" with 40 letters and digits, and the question "Is that the same Key check Google Cloud Shell printed?"

**12.** Compare that Key check with the one in the Google tab. If every letter and digit is the same, type `yes` and press Enter.

What you should see: four headings one after another, "Giving the temporary copy a new password of its own", "Opening the way in for the address this CloudShell uses", "Making the backup file and encrypting it", "Sending the encrypted file straight to the private bucket on Google Cloud", then "Sent. Numbers for Claude" and five lines of numbers. The last two lines are "The way in to the temporary copy is closed again." and "Next: bash aws-by-hand.sh cleanup".

**Stop if** the two Key checks differ. Type `no`. Nothing is encrypted or sent. Go to step 13 and tell Claude.

**Stop if** a line starts `STOPPED:`. There are two kinds.

- Before you have typed `yes`, nothing has been changed, and the line says what to do. "That isn't the line", "The line didn't arrive whole" and "The key in the line can't be read" mean the paste went wrong: do step 10 again with the same `HICOACH1.` line. "There is no temporary copy" and "The temporary copy isn't ready yet" say so themselves. None of these prints "Next:".
- After you have typed `yes`, whatever the line says, `dump` ends with "Next: bash aws-by-hand.sh cleanup". Go to step 13 and send Claude the `STOPPED:` line. To try again after the clean-up, start from step 7, with a new line from step 8.

**Stop if** the line before "Next:" reads "Couldn't check that the way in to the temporary copy is closed." Go to step 13 at once: the clean-up deletes the firewall group and the copy.

**13.** Straight away, paste this line and press Enter. It deletes the temporary copy and everything made for it.

```sh
bash aws-by-hand.sh cleanup
```

What you should see: "AWS is deleting it. This takes 5 to 10 minutes." and, at the end, "Gone: the temporary copy, its backups, its subnet group, its firewall group, and the files here."

**Stop if** it says something couldn't be deleted yet. Wait 10 minutes and run the same line again. It is safe to run as often as needed.

**14.** Paste this line and press Enter. It checks the live database is as it was.

```sh
bash aws-by-hand.sh confirm
```

What you should see: "Status now: available" and "The live database's settings are exactly as they were, and nothing temporary is left." During the nightly backup the status can read "backing-up", which is normal.

**Stop if** it says the settings differ or the status is anything else. That may be somebody else's change, made while you worked. Tell Claude at once.

**Stop if** it says "Cleanup hasn't finished". Run step 13 again first.

**15.** In the Google Cloud tab, run:

```sh
bash rehearsal.sh load
```

**16.** When it asks for addresses, press Enter without pasting anything.

What you should see: "Cloud SQL is loading it. A big copy can take an hour." Press Enter now and then so the window stays open. At the end: "Loaded. These are counts only; send them to Claude", then "Tables:", "Rows in all:" and one line for each table.

**Stop if** a line starts `STOPPED:`. Send Claude that one line and nothing else on the screen. It holds only the kind of error; what Google keeps of the full message, and who can read it, is in `docs/deploy/rehearsal.md`, "Loading a copy of v1". The locked file stays in the bucket for about 3 days (Google can be a day late deleting it), so `load` can be run again once Claude has read the line. If it says Cloud SQL couldn't load the file, the copy may be half filled: don't use it. Running `load` again empties it and starts over.

**17.** Do "Look with your own eyes" above.

### Clean-up checklist

Tick each before you close the tabs.

- [ ] `bash aws-by-hand.sh cleanup` ended with "Gone:".
- [ ] `bash aws-by-hand.sh confirm` ended with "exactly as they were".
- [ ] RDS, "Databases": nothing named `hicoach-rehearsal-temp`.
- [ ] RDS, "Snapshots" and "Automated backups": nothing named `hicoach-rehearsal-temp`.
- [ ] RDS, "Subnet groups": nothing named `hicoach-rehearsal-temp`.
- [ ] EC2, "Security Groups": nothing named `hicoach-rehearsal-temp`.
- [ ] `bash rehearsal.sh load` ended with "The encrypted file and the decrypted copy are deleted from the bucket."

### Send me these numbers

Only these. No names, no addresses, no passwords, nothing that ends in `amazonaws.com`, and no 12-digit
number.

From `look`:

- PostgreSQL version of v1
- Storage of v1, in GB
- `pg_dump` here
- Free storage here, in MB

From `dump`:

- `pg_dump` used
- Database size, in MB
- Encrypted file, in bytes
- `pg_dump` took

From `load`:

- Tables, Rows in all, and the rows for each table. Table names are fine: they are v1's own and hold nobody's details.
- Encrypted file, bytes and parts
- Time taken

From `bash rehearsal.sh status`:

- `pg_restore` here
- `gpg` here

If a command prints an error you don't understand, tell Claude which step it was and the line that
starts `STOPPED:`. Leave out any other line.

---

## To confirm on screen

None of these could be checked from where this page was written. Amazon's own help pages could not be
opened from there either.

1. Every label in step 1 of part 1: "Policies", "Create policy", "JSON", "Review and create", "Users", "Create user", the console-access tick box, "Attach policies directly", "Security credentials", "Create access key", "Other", "Retrieve access keys".
2. "Deactivate" and "Activate" under "Actions" beside an access key, and that a deactivated key stops download addresses signed with it.
3. Where a Claude cloud environment's variables are edited, and that a new session is needed to see them.
4. GitHub's "Copy raw file" button.
5. The CloudShell icon, how long CloudShell waits before it ends an idle session (AWS's page says 20 to 30 minutes and that a running program doesn't count; read through a web search only), that the home folder is kept when a session ends, and whether CloudShell warns before pasting a long line.
6. Whether CloudShell has `gpg`, which `pg_dump` it has, and whether it can install the PostgreSQL tools of the version on the Google side (17 at most, the package `postgresql17`). The script installs that version and not v1's own, because a newer `pg_dump` reads an older database. `look` prints the first two. The same for the helper machine's Amazon Linux 2023 image: that its `gpg` takes `--recipient-file`, and which PostgreSQL versions it can install.
7. Whether CloudShell's address on the internet stays the same for a whole session, and whether other accounts' CloudShell windows share it. If it changes between the firewall step and the dump, `dump` stops with "Can't reach the temporary copy". The page assumes it may be shared.
8. Every AWS price on this page.
9. The names of the console pages in "Look with your own eyes".
10. The 16 KB limit on a helper machine's start-up script and the 5 GB limit on one upload to S3. Both are from memory.

## What has been tried, and what has not

- Tried on a developer machine, 12 Dec 2026: `aws-by-hand.sh` from `look` to `confirm` against a stand-in for AWS and a made-up database. That included `dump` ending well and ending badly (a failed upload, a `pg_dump` that is too old), with the firewall rule gone each time; a paste that was cut off, with nothing holding the upload address left on disk; `restore` where the copy never becomes ready or fails, each ending in a `STOPPED:` line (the 45 minutes were skipped, not waited); and `cleanup` with a snapshot left, with a backup left and with nothing left. A session that CloudShell ends could not be tried. A file made that way was loaded by `rehearsal.sh load` against a stand-in for Google Cloud. The locking and unlocking, the split into parts and the fingerprint checks were tried on made-up data.
- Run for real, 12 Dec 2026, part 1 (the limited login): Claude's helper session made the temporary copy from a snapshot, wrote the encrypted file in 1 part of 3,023,500 bytes and deleted the copy, the helper machine and the firewall group in about 13 minutes; Joshua loaded the file with `bash rehearsal.sh load` (52 tables, 47,157 rows, 5 min 32 s); the helper then deleted the bucket and found nothing named `hicoach-rehearsal` left and v1's database, snapshots and settings as before. The helper's scripts for the AWS side are not in this repository. Its estimate of the cost is 2 to 3 US cents; the AWS bill has the real figure. Two things came out of the run: the copy inherited v1's enhanced monitoring, so a few minutes of the copy's CPU and memory figures (no rows) may sit in the account's monitoring log; and long download addresses copied out of the chat arrived changed in Cloud Shell twice, which is why step 8 now takes a block of short lines.
- Not run: part 2 (the by-hand AWS steps) against AWS.
