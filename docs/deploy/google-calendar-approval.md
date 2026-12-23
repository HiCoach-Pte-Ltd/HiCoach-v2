# Google's approval of the calendar connection: the text and the video

This is for section E, item 3 of `joshua-steps.md`. It has the text to paste into Google's form, and a script for the video Google
asks for, click by click.

**How this was checked, on 23 Dec 2026**

- What HiCoach asks for and does was read from the code (`backend/app/services/google_calendar/`). What HiCoach shows in each scene was run in
  code against a stand-in for Google, with the made-up people of the test site and with the stores' reviewers' two sign-ins.
- Nobody has clicked through it on a screen yet, and it hasn't been tried with the real Google.
- Google's help pages don't open from Claude's machine. What they ask was read only as extracts in a search engine. The pages, for you
  to open: [the video](https://support.google.com/cloud/answer/13804565), [sending the request](https://support.google.com/cloud/answer/13461325),
  [questions and answers](https://support.google.com/cloud/answer/9110914).
- **(from memory)** marks a button or menu of Google's, Windows' or YouTube's that may have another name.

## When to send it

**Recommended: right after the night. Practise on the test site before.** (Claude's choice, 23 Dec 2026, for you to change.)

- Google's page says that a test version of an app can't be approved, that test and real versions belong in separate projects, and that
  one key in the project that isn't ready can get the whole request refused. The test site's key and the live key are both made in the
  project `hicoach-app`.
- Google checks that you own every web address in the settings. The test site's address ends in `run.app`, which is Google's own.
- The video has to show the key the request is for. Until the night, a coach who connects on the live server comes back to the test
  site's app (`live.md`), so the coach's part can't be filmed there earlier.

What it costs you: until Google says yes, everyone who connects sees "Google hasn't verified this app", and at most 100 Google accounts
can connect in all, with those of the test site counted. Google says the review takes up to 10 days. The stores' texts leave out the line about
Google Calendar until then (`store/texts.md`). Apple Calendar on the iPhone isn't affected.

**What you can do today:** Google's check of the name and logo, 2 to 3 working days. It is in the
[Google Auth Platform](https://console.cloud.google.com/auth/branding) of `hicoach-app`, under **Branding**. If it says that they are
verified, there is nothing to do. If not, press the button to verify them **(from memory)** and send Claude a picture of what it says.

## The text for the form

HiCoach asks for three permissions and no others. Paste each text where the form asks why you need that permission. If the form
has one box for all three, paste the short version.

**1. `https://www.googleapis.com/auth/calendar.calendarlist.readonly`**

> HiCoach is an app where students in Singapore book and pay for lessons with sports coaches. When a coach connects Google Calendar,
> HiCoach reads the list of their calendars and shows it on the "Google Calendar" screen under "Calendars that block lesson times". The
> coach ticks the ones that count, for example a work calendar as well as the main one. For a student or parent, HiCoach uses the list to
> find their main calendar. For both, it uses the list to find the "HiCoach" calendar again if it was made before, so that it isn't made
> twice. HiCoach stores each calendar's ID and name, and which one is the main one. We don't know a narrower permission that gives the list
> of calendars.

**2. `https://www.googleapis.com/auth/calendar.freebusy`**

> HiCoach reads when the person is busy during the next 12 weeks, so that lessons aren't booked over their plans. It asks only about the
> calendars the coach ticked, or a student's main calendar. It gets only start and end times. It never receives the title, place, guests or
> description of an event. A coach's busy times can't be booked: a student sees that the time isn't free, never why. A student's busy times
> are shown only to that student, as "Busy for you" beside a time on the coach's booking page. HiCoach reads the times every 15 minutes and
> again just before a booking is saved, so it needs access while the person isn't using the app. The times are deleted when the person
> disconnects. We chose this instead of calendar.readonly or calendar.events.readonly because those would also show us what the events are.

**3. `https://www.googleapis.com/auth/calendar.app.created`**

> HiCoach makes one extra calendar called "HiCoach" in the person's Google account and keeps their booked lessons and group classes in it.
> It adds an event when a lesson is confirmed, changes the event when the lesson moves, and deletes it when the lesson is cancelled. If a
> coach deletes or moves an event there, HiCoach puts it back and tells the coach, because the lesson itself is still booked. It reads
> events only in this calendar, to see whether they still match the lessons. When the person disconnects, HiCoach takes the coming lessons
> out. We chose this instead of calendar or calendar.events because HiCoach never needs to see or change events in a calendar it didn't
> make.

**The short version, for one box**

> HiCoach lets students in Singapore book lessons with sports coaches. Connecting Google Calendar is optional.
> calendar.calendarlist.readonly: a coach sees their calendars and ticks which ones block lesson times. It also finds a student's main
> calendar, and the HiCoach calendar if it exists.
> calendar.freebusy: reads only the start and end of busy times, so lessons aren't booked over the person's plans. We never receive event
> titles or details, so we don't ask for calendar.readonly.
> calendar.app.created: makes one calendar called "HiCoach" and adds, moves and deletes the person's lessons in it. We never see or change
> events in other calendars, so we don't ask for calendar.events.
> HiCoach needs access while the person is away, to keep busy times and lessons up to date. Disconnecting in HiCoach deletes the busy times
> and our access.

**If the form asks for them**

| Box | What to put |
|---|---|
| Home page | `https://hicoach.app` |
| Privacy policy | `https://hicoach.app/privacy`. Its part "Google Calendar" says what is read and written, and has Google's "Limited Use" sentence |
| Terms | `https://hicoach.app/terms` |
| The video | The YouTube link from below |
| A sign-in for Google's reviewer | Don't put a password in the form. If Google asks for one, tell Claude the same day |

## Before you record

1. **The place.** The clicks are the same in both. Only these differ:

   | | Practice, on the test site | The real one, after the night |
   |---|---|---|
   | First | Section E, items 1 and 2 | `live.md`, "Google Calendar": the key `HiCoach live calendar` is in, and the workflow has run |
   | Coach app | `https://coach.hicoach.app` | `https://coach.hicoach.app` |
   | The coach | Daniel: `daniel@example.sg` | Coach Sample: `coach@app-review.example` |
   | The student's calendar page | `https://hicoach-backend-staging-139369729295.asia-southeast1.run.app/account/calendar` | `https://hicoach.app/account/calendar` |
   | The student | Lisa: `lisa.moh@example.sg` | Student Sample: `student@app-review.example` |
   | The coach's booking page | The same address, with `/daniel-reyes` in place of `/account/calendar` | `https://hicoach.app/coach-sample` |

   All four are made up. Never film a real coach or student. Section A, "Before you start", says where to read the test site's
   password. The two passwords for the live site are the ones you gave the stores (section O).
2. **A Google account with nothing private in it.** The video shows its name, its address and its calendar, and anyone with the link can
   see that. Make a new one for this, or use a spare one. Don't use your own.
3. **A clean window.** In Chrome, click the round picture at the top right → **Guest** **(from memory)**. A Guest window shows no
   bookmarks and no other accounts. Do everything below in it.
4. **Three tabs, in this order:**
   - `https://calendar.google.com`, signed in with that Google account. Go to next week. On **next Tuesday, 7:00 pm to 8:00 pm**, add an
     event called `Dentist` in the main calendar and save it. Both made-up coaches work at that hour, and it has to be one they work.
   - The coach app, signed in as the coach.
   - The student's calendar page, signed in as the student.
5. **Nothing connected yet.** In the coach app: the round picture at the top of **Home** → **Google Calendar**. Both this screen and the
   student's page must show the button **Connect Google Calendar**.
   - On the test site they start as "Connected as daniel.reyes@gmail.example" and "Connected to lisa.moh@gmail.example.". Those accounts
     are made up. Press **Disconnect** on both. The coach app asks once more: **Disconnect**.
   - If this Google account is connected to anyone else in HiCoach, disconnect it there too.
   - If Daniel's **Schedule** shows no lesson from tomorrow on, first run **Actions → Staging → Run workflow** with "Reload the sample
     week" ticked, then disconnect both again. It starts Daniel's lessons again from this week.
6. **The recorder.** Record the whole screen, with the microphone on.
   - Windows: press **Windows + Shift + R**, drag over the whole screen, then **Start** **(from memory)**.
   - Mac: press **Shift + Command + 5**, choose **Record Entire Screen**, choose your microphone under **Options**, then **Record**
     **(from memory)**.
   - Turn notifications off. Make the browser window full size, with the address bar in the picture.

## The video, about 5 minutes

Say the words in quotes, in English, slowly. If you make a mistake, wait two seconds and say it again. Type passwords before you record,
and never open the page with a key's **Client secret**.

**Scene 1. What HiCoach is.** Coach app, **Home**.

> "This is HiCoach. Students in Singapore use it to book lessons with sports coaches. I'll show how a coach connects Google Calendar, and
> then how a student does. The people here are made up."

**Scene 2. The calendar before.** Tab 1, Google Calendar, next week.

> "This is the coach's Google Calendar. On Tuesday at 7 pm there is a private event, called Dentist."

**Scene 3. Google's page.** Coach app: the round picture → **Google Calendar** → **Connect Google Calendar**.

> "The coach presses Connect Google Calendar. HiCoach opens Google's page."

1. Choose the Google account. If you see "Google hasn't verified this app", press **Advanced → Go to HiCoach**.
2. On the page that asks for the permissions, look at the bottom left. The language must be **English**. If it isn't, change it there.
3. **Stop on this page.** Click once in the address bar and press the right arrow key until you see `client_id=` and the number after it.
   Wait 5 seconds: Google wants to see it.
4. Move the mouse slowly over the name **HiCoach** and over each of the three permissions.

   > "The app is called HiCoach. It asks for three permissions: to see the list of the coach's calendars, to see when the coach is busy,
   > and to make a calendar of its own and keep lessons in it."

5. Tick all the boxes and press **Continue**. You should see the coach app again, with "Google Calendar connected."

**Scene 4. The first permission, the list of calendars.** Stay on that screen. Point at "Calendars that block lesson times".

> "HiCoach reads the list of the coach's calendars and shows it here. The coach ticks the calendars that block lesson times. The main
> calendar is ticked to begin with. This is the permission calendarlist.readonly."

**Scene 5. The second permission, busy times.** Coach app: **Schedule → Day**, then next Tuesday. You should see "Busy · Google
Calendar" at 7:00 pm.

> "HiCoach knows that the coach is busy from 7 to 8. It doesn't know that it is the dentist. It reads only the start and the end. This is
> the permission calendar.freebusy."

Tab 3: open the coach's booking page and go to next Tuesday. Under **Evening**, 7:00 pm is crossed out. Click it: a line says that the
coach isn't free from 7:00 to 8:00 pm.

> "A student who books with this coach sees that 7 pm isn't free. The student isn't told why."

**Scene 6. The third permission, the HiCoach calendar.** A minute after Scene 3 or later: tab 1, Google Calendar. Load the page again. On
the left there is now a calendar called **HiCoach**. Click a lesson that starts with "[HiCoach]". If you see none, look at this week and
the week after next.

> "HiCoach made a calendar called HiCoach and put the coach's lessons in it. When a lesson moves or is cancelled in HiCoach, it changes
> here too. The coach's own events stay as they were. This is the permission calendar.app.created."

**Scene 7. Disconnecting.** Coach app: the round picture → **Google Calendar** → **Disconnect**, then **Disconnect**. Tab 1: load the page
again. The coming lessons are gone.

> "The coach can disconnect at any time. HiCoach takes the coming lessons out, deletes the busy times it held, and gives up its access."

**Scene 8. The student.** Tab 3: open the student's calendar page again and press **Connect Google Calendar**. Go through Google's page as
in Scene 3, with the same Google account. You should see "Google Calendar connected. Your lessons appear in it within a minute."

> "Students and parents can connect too, with the same three permissions. HiCoach uses their main calendar, and puts their lessons in the
> HiCoach calendar."

Open the coach's booking page again and go to next Tuesday. 7:00 pm can be picked again, and it says "Busy for you".

> "The student sees which times clash with their own calendar. Only the student sees this. The coach doesn't."

After a minute, load tab 1 again and show the student's lessons in the HiCoach calendar.

> "That is all HiCoach does with Google Calendar. Thank you."

Stop the recording. Then press **Disconnect** on the student's calendar page.

**Look at the video once before you send it.** All of these have to be in it:

- [ ] Google's page in English, with the name HiCoach and all three permissions
- [ ] the address bar with `client_id=` and its number. In the real one it is the number of `HiCoach live calendar` under **Google Auth
      Platform → Clients**
- [ ] each of the three permissions in use: the list, the busy hour, the lessons
- [ ] no password, no key, no real person

## Sending it

1. **YouTube.** Open `https://studio.youtube.com`. **Create → Upload videos**, choose the file. The title:
   `HiCoach: connecting Google Calendar`. Choose that it isn't made for kids. Press **Next** until **Visibility**, choose **Unlisted**, then
   **Save**, and copy the link **(from memory)**. Not **Private**: Google's reviewer couldn't open it.
2. **Take the test site's key out**, so that the project holds only the real one. In this order, or the test site can't connect calendars
   but still offers to:
   1. GitHub → **Settings → Secrets and variables → Actions → Variables**: delete `STAGING_GOOGLE_CALENDAR`.
   2. **Actions → Staging → Run workflow**, and wait for the green tick.
   3. Google Cloud console, project `hicoach-app` → **Google Auth Platform → Clients** → `HiCoach calendar (test)` → **Delete**.
3. **Audience** must say **In production**. **Data access** must show the three permissions above and no other calendar permission.
4. **Verification centre → Prepare for verification.** Paste the text and the video's link, then press **Submit for verification**. If the
   form asks something this page doesn't answer, send Claude a picture of it before you press.
5. If Google says that you have to own an address ending in `run.app`, stop and tell Claude. The test site's Google sign-in may still
   have it.
6. Google answers by email, and the review stops until you reply. Send Claude each email the same day.
