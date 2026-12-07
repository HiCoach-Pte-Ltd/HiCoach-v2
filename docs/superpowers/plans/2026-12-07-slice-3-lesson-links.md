# Slice 3: lesson links, the student's confirm page and Invite

Plan of 7 Dec 2026. The spec is `docs/requirements.md`: "Payment links (Decided)", "New students" and
"Lesson links and Invite: answers of 7 Dec 2026". The designs are in `design/canvas/project/`:
`New-lesson`, `Link-share`, `Link-waiting`, `Link-confirmed`, `Invite-students`, `Invite-share`
(`Invite-choose` belongs to the set-up journey, slice 6).

It is merged in three pieces, each its own pull request: A, the backend for the coach; B, the student's
pages; C, the app screens.

## What slice 2 already gives us

A lesson link is already a `Lesson` with status `waiting_for_student` (`created_via: payment_link`).
Schedule, Home and the lesson lists show it; it doesn't block time (`Coach::FreeSlots`,
`Series::TakenWeeks` treat it as taken for offers only); the coach can withdraw it
(`Lessons::CancelByCoach`, no reason or charge); and when another request takes its time,
`Requests::DeclineCompeting.lesson_links` cancels it and tells the payer.

## Rulings made while planning (Claude, 7 Dec 2026; small, reversible)

- A link for a "New student" has no account behind it yet, so `lessons.payer_id` may be empty while
  the lesson waits for the student. The learner is a `Learner` named "New student" with no user; the
  claim fills in the name and the payer.
- A series link is a `RecurringSeries` with the new status `waiting_for_student`, plus its first
  4 weeks of lessons waiting for the student (as a student's series request has its weeks waiting for
  the coach). If any of its weeks is taken by someone else, the whole link closes, as a waiting series
  request is declined whole.
- A lesson link's length: 30 minutes to 3 hours, in 30-minute steps. Price: the coach's hourly rate
  for the sport times the length; no travel fee until distance surcharges are built ("No travel fee
  for this place").
- A coach who teaches more than one sport picks the sport on the form; with one sport it isn't shown.
- A link that reaches the lesson's end unaccepted is cancelled with reason `no_answer_from_student`
  (no charge, no penalty point; the cancelled list shows it), and its page says it closed.
- Booking page addresses: 3 to 30 characters, lowercase letters, digits and single hyphens, not
  starting or ending with a hyphen, and not one of the site's own words (`l`, `p`, `explore`, `admin`,
  `api`, `up`, `coach`, `help` and similar).
- Invite list entries are deleted 90 days after they were added. "When the student joins" needs the
  booking page sign-up of slice 7, which deletes the entry then.

## Piece A: the backend for the coach

1. **Data.** `lesson_links` (code, coach, lesson or series, for a child, who chooses the place,
   claimed by and when, why it closed); `lessons.payer_id` may be empty while waiting for the student;
   series status `waiting_for_student`; `coach_profile_old_slugs`; `invited_students` (coach, name,
   mobile, sent at). The code: 10 Crockford base-32 characters from `SecureRandom`, shown as
   `K7QM4-XP2RD`, unique.
2. **Checking a time.** `GET /coach/lesson_links/check`: refusals as for accepting (a confirmed
   lesson, a series' held week, a holiday); warnings that don't stop the link ("Outside your weekly
   hours", "Your Google Calendar is busy then"); the price line.
3. **Finding a student.** `GET /coach/students?query=`: the coach's students by learner or payer
   name, with "Parent of Chloe" for a parent.
4. **Sending a link.** `POST /coach/lesson_links`: makes the lesson (or series and its first weeks)
   waiting for the student, and the link. Answers the address, the code and the ready-made message.
5. **The waiting link on the coach's side.** Lesson details gain `link` (address, message, and "If
   Lisa hasn't confirmed by the end of the lesson, 9:00 am on Wed 16 Dec, the link closes."); every
   card, list and line copes with "New student" and no payer.
6. **Closing.** At the lesson's end (the existing lapse job); and when the time is taken:
   `DeclineCompeting` marks the link taken, tells the payer if there is one, and tells the coach.
7. **Booking page address.** `GET` and `PATCH /coach/booking_page`; the old address is kept.
8. **Invite list.** `GET`, `POST`, `DELETE /coach/invited_students` and `POST .../sent`; the
   message with each student's own name; the 90-day clear-out.
9. **Editing a lesson.** `PATCH /coach/lessons/:id`: title, both of the coach's notes, the place
   and who books the court; for a series lesson, this lesson or all later ones.

## Piece B: the student's pages (Rails pages in the backend)

1. Layout in HiCoach's look, kept out of search engines, no address passed to other sites, and wrong
   codes slowed down.
2. `/l/:code`: the lesson, its price and who books the court; sign in; confirm. Other states: claimed
   by someone else, closed at the lesson's end, cancelled by the coach, time taken (with the coach's
   booking page), and confirmed (the booking details page).
3. Sign-in on the web: email and password for existing accounts; Google and Apple once their web
   settings are added (steps for Joshua in `docs/deploy/staging.md`).
4. Claiming and confirming: a new student gives their name (for a child, the child's); confirming
   makes the lesson confirmed (or the series active), declines competing requests, adds the student to
   the coach's students and tells the coach. "Payment comes in a later update" until slice 4.
5. `/:slug`: the simple booking page; an old address forwards to the new one.

## Piece C: the app

1. New lesson (the `New-lesson` design), then the share step (`Link-share`): copy, WhatsApp, and the
   phone's own share sheet.
2. The waiting lesson page (`Link-waiting`), with "Share the link again".
3. Invite (`Invite-students`, `Invite-share`): the booking page address with copy, share and change;
   the list of students to invite; "Send on WhatsApp" opens the chat with the message ready.
4. Editing a lesson's title, notes, place and who books the court.
5. Wire the entry points that now say "coming in a later update".

## Progress

- 7 Dec 2026: plan written; the answers recorded in the spec.
- 7 Dec 2026: piece A in PR #44. Piece B built: the link page, web sign-in (Google and Apple buttons
  appear once their web client ids are set; steps in `docs/deploy/staging.md`), confirming, and the
  simple booking page. Ruling: the student pages send `Referrer-Policy: strict-origin` (only
  `https://hicoach.app` ever leaves, never the path with the code), because Google's sign-in button
  doesn't work with `no-referrer`.
- 7 Dec 2026: piece B in PR #45. Piece C built: New lesson (student search, "New student" with "For
  a child", date, start, length, repeats, place or "Leave it to the student", who books the court,
  title and notes, the price and the check's refusal and warnings), then the lesson opens with "Share
  the link" (copy, WhatsApp, Messages, Mail, the phone's own share sheet); the waiting block on the
  lesson with "Share the link again"; "Edit details" (asks this lesson or all later for a series);
  Invite (booking page copy, share and change; add by name and mobile, or from contacts where the
  browser allows; "Send on WhatsApp" marks the student sent). Home's and Schedule's "Send a lesson
  link" and "Invite" now open these. No sport picker yet: the app has no list of the coach's sports,
  so a coach with several sports gets the API's `link_sport` sentence.
