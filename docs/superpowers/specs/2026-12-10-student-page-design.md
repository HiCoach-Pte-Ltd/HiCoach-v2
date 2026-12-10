# One student's page in the coach app: design

Written 10 Dec 2026 with Joshua. The preview (phone, computer, new student) was approved by Joshua
on 10 Dec 2026.

## Why

The Students tab lists every student with their figures. Joshua: "clicking in should tell me more
details like the lesson history of the student". Tapping a student's card opens a page for that
student.

## What the coach sees (Decided by Joshua, 10 Dec 2026, unless marked)

The page has four parts (Decided: lesson history, upcoming lessons, credit and packages, and
Daniel's private note), top to bottom:

```
←  Chloe
┌──────────────────────────────────────────────┐
│ (C)  Chloe                                   │
│      9 this year · Lisa Moh pays             │
│ 14 lessons · S$1,120 earned · Last lesson Tue 8 Dec │
│ ████████░░  Lisa has 3 h of tennis credit left, expires 30 Nov 2027 │
│ [ Message ]  [ New lesson ]  [ Package ]     │
└──────────────────────────────────────────────┘
YOUR NOTE
┌ Backhand is getting stronger. Wants to try the junior league. ┐
Saved Sat 5 Dec · only you see this                 [ Save ]
COMING UP
(lesson cards, the same as Schedule's; tapping one opens the lesson)
HISTORY
Tue 8 Dec · 4:00 to 5:00 pm · Bishan court 2      S$76.28 earned
Sat 5 Dec · 9:00 to 10:00 am · Bishan court 2     Cancelled by Lisa
Sat 28 Nov · 9:00 to 10:00 am · Bishan court 2    S$76.28 late cancel
Sat 21 Nov · 9:00 to 10:00 am · Bishan court 2    Rained off
[ Show more ]
```

- **Top card:** the same figures, credit lines and three buttons as the student's card on the
  Students tab, and they come from the same server code, so the two never disagree. A new student
  shows "No lessons yet · Next lesson Sat 19 Dec, 9:00 am" as the tab does.
- **Your note:** one note per student that the coach keeps editing (Decided: "One note"). Only the
  coach sees it: never the parent, the student, or another coach. It is per child, so Chloe's and
  her brother's notes are apart even with the same parent. Empty, the box says "Add a note about
  Chloe. Only you see it." Save is off until the text changes; after saving, the line under it
  says "Saved Thu 10 Dec · only you see this". Saving an empty box removes the note.
- **Coming up:** the student's lessons that haven't happened yet and are still on (waiting for the
  coach, waiting for the parent, or confirmed), and a confirmed lesson under way until it ends, soonest first, as the usual lesson cards. Nothing
  coming up: the part says "Nothing booked".
- **History:** the student's finished lessons, newest first, 20 at a time, then Show more for the
  next 20 (Decided: "20, then Show more"). Each row has the day, the time, the place and what
  happened (Recommended, for Joshua to correct):
  - taught: what the coach earned from it after HiCoach's fee, "S$76.28 earned"; "Taught" when no
    money came with the lesson itself (credit from a package paid upfront, or a free lesson);
  - a charged late cancellation: "S$76.28 late cancel";
  - cancelled for rain: "Rained off";
  - cancelled by the parent or student: "Cancelled by Lisa"; by the coach: "Cancelled by you";
    any other cancellation: "Cancelled";
  - turned down: "Declined".
  A chargeback on a lesson takes its amount off that lesson's figure; at S$0 or below the row says
  "Taught" or the cancellation words with no amount. Tapping a row opens that lesson.
  Rows go by the lesson's own date, not when it was cancelled. A cancelled lesson whose date is still
  to come shows straight away, above the lessons before it (Decided: "keep it at the top", in the
  right date order however many are cancelled).
- Nothing in history: "No lessons yet".

On a computer the page sits in the same 504 px column as the Students list, aligned left.

## How it is built (Recommended, for Joshua to correct)

- `GET /api/v1/coach/students/:learner_id`: the top card (one row in the Students tab's shape),
  the note, the coming-up lesson cards and the first page of history.
- `GET /api/v1/coach/students/:learner_id/history?page=2`: the next 20 history rows.
- `PUT /api/v1/coach/students/:learner_id/note` `{text}`: saves the note and answers with it.
- A new table, `student_notes`: one row per coach and learner, the text (at most 2,000
  characters) and when it was saved.
- A learner who is not the coach's student is not found (404), for all three.
- Two pull requests against `main`: the server first, then the screen.

## Not in this piece

- Editing the student's name or age, removing a student, or a note per lesson (lessons already
  have their own private note).
- Filters or search inside history.
- Group-class history.

## Must not happen

- The note shown to anyone but the coach who wrote it.
- A figure on the page that disagrees with the student's card on the Students tab.
- Another coach's student, lessons or money on the page.
- A phone number or email on the page.
