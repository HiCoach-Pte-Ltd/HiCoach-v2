# Slice 6: coach set-up

Plan of 7 Dec 2026. Joshua answered the questions at the end the same day; the answers are in
`docs/requirements.md`, "Coach set-up, 7 Dec 2026" (with shorter cancellation windows and a
night-before choice, a coach-picked start date for price rises, admin moving a listing to another
sport, and a "no reschedules" choice added). The spec is
`docs/requirements.md` (Smart scheduling with travel time, Distance surcharges, Booking a lesson's
minimum notice, Recurring lessons' price rises, Cancellations, Weather, Multiple sports, the
features table's profile picture, showcase video and six coach tags). The roadmap's line: "Availability;
smart scheduling with travel time; minimum booking notice; sports and rates, and adding a new sport;
distance surcharge tiers; the cancellation window and weather step settings; price rises; the profile
picture and showcase video; the six coach tags."

Designs in `design/canvas/project/`: `Setup-path` (the six steps), `Setup-hours` (weekly hours),
`Home-new-coach` (Home on day one, with "Get set up 2 of 6 done") and `Invite-choose` (step 6). The
other screens (sport and rate, photo and video, the settings below) have no design yet; they are
built in the design system's style, as forms.

## What already exists

- `coach_profiles` (slug, `photo_url`, bio), `coach_sports` (hourly rate per sport, at least the
  S$1.04 minimum), `sports`, `weekly_availabilities` (weekday, start and end minute). Sample data
  fills them; no screen edits them yet.
- Every lesson and series stores its own `cancellation_window_hours` (24 today, from a constant), so
  a change to the coach's window can't reach lessons already booked unless we choose to.
- Weather reports round to a step; today the step is always 15 minutes.
- `Coach::FreeSlots` works out free times (for suggestions and New lesson); it doesn't know travel
  time or minimum notice yet.

## Pieces (each its own pull request)

- **A, backend:** coach settings (cancellation window, minimum notice, travel time, weather step,
  reschedule time limit, surcharge tiers and the no-trip choice, tags); weekly hours; sports and rates,
  adding a new sport; price rises; photo and video upload; the set-up progress Home shows. Travel time
  and minimum notice applied in `Coach::FreeSlots` (so New lesson's warnings and suggested times use
  them now; the student booking page in slice 7 uses the same code).
- **B, app:** the set-up path and its steps, Home's day-one card, and a Settings screen for
  everything after set-up.

## Questions for Joshua

Each has a recommendation; "yes to all" is a fine answer.

1. **Where the settings live after set-up.** The tabs are Home, Schedule, Students, Messages, Wallet,
   and no design has a Settings screen. Recommended: tapping the coach's photo or initials at the top
   of Home opens "Your profile and settings" (on a computer, also at the bottom of the left menu).
2. **Packages in the "Rate and packages" step.** Packages are slice 5. Recommended: in slice 6 the
   step sets the hourly rate only, says "Packages come soon", and slice 5 adds them to the same step.
3. **Cancellation window choices.** Default 24 hours. Recommended choices: 12, 24, 48 or 72 hours.
   And a change applies to lessons booked after it; lessons and series already booked keep the window
   they were booked with (as rates do), so a student is never caught by a window they didn't agree to.
4. **Minimum booking notice choices.** Default none. Recommended: none, 1, 2, 3, 6, 12 or 24 hours.
5. **Price rises: when a rise reaches existing recurring lessons.** The spec says the coach picks all,
   some or none of their series, students are told, and only lessons not yet held change. Recommended:
   a rise reaches a series' lessons that start 14 days or more after the student is told (so nobody is
   surprised by a lesson already planned or a card hold already placed), and the student can cancel the
   series free, as they always can. A price drop applies to lessons not yet held straight away.
6. **Photo and showcase video.** Recommended: a photo (JPG, PNG or HEIC, cropped square in the app)
   and one video up to 60 seconds and 100 MB (MP4 or MOV), stored in a private Google Cloud Storage
   bucket and served through signed links. They show to students at once; HiCoach can remove one from
   the admin panel later. No reviewing before they show.
7. **Adding a new sport.** Recommended: the coach picks from HiCoach's list (Tennis at launch, plus
   any added since). If theirs isn't there they type its name; it's added to the list and to search at
   once, and HiCoach can rename or merge duplicates ("Pickle ball" into "Pickleball") from the admin
   panel.
8. **Distance surcharges need the coach's base and Google Maps.** The coach sets where their trips
   start (an address or postal code), and lesson places need to become real places on a map, not typed
   text. That needs Google Maps Platform (Places for typing a place, Routes for the travel distance),
   which costs a little per search after a free monthly allowance, and a key you set up in Google
   Cloud. Recommended: slice 6 builds the tiers, the base and the no-trip choice and saves them;
   picking places from Google Maps and adding the surcharge to prices comes in its own small piece
   once you've made the key (I'll write the steps). Tier limits: up to 5 tiers, distances in whole
   km, amounts in whole dollars.
9. **The reschedule time limit** (7 Dec: no limit unless the coach sets one). Recommended choices: no
   limit, 2, 3 or 5 times.
10. **Weather step for lessons already booked.** Not a question after all: rule 11 of the plan review
    (5 Dec 2026) already says a lesson keeps the step it was booked with, like its rate. The
    recommendation here was wrong and is dropped.

## Progress

Piece A is split in three pull requests, so each is small enough to review in one sitting:

- **A1 (7 Dec):** becoming a coach (`POST /coach/profile`), the set-up path's progress, the settings
  (cancellation window with the night-before choice, minimum notice, travel time, weather step,
  reschedule limit, surcharge tiers with the trip start and the no-trip choice, tags), weekly hours,
  sports and rates with typed new sports. Lessons and series now keep the window and weather step they
  were booked with; the coach's reschedule limit caps the times they offer; a link for a sport without
  its rate is refused (`rate_needed`).
- **A2 (built, 8 Dec 2026):** new prices: the price sheet, a rise or drop reaching all, some or none of the recurring classes (a rise from 14 days after students are told or a later date; a drop at once), one-off lessons and sent links keeping their price, the planned rises and calling one off.
- **A3 (built, 8 Dec 2026):** photo and showcase video upload: the app sends each file straight to a private Cloud Storage bucket through a signed link, then attaches it; the set-up step needs both. The bucket is Joshua's step 5 in `docs/deploy/staging.md`.

Piece B, the app, in three pull requests:

- **B1 (built, 8 Dec 2026):** a new login is made a coach at once and opens the set-up path; the path's
  six steps; the Sport, Rate (a sport's first rate, for new bookings) and Weekly hours steps; the
  Invite step is the Invite screen (sharing or copying the booking page marks it done); Home's "Get set
  up" card while set-up isn't complete, and "Set your hours" when there are none. Home's answer carries
  the set-up progress (`setup`).
- **B2 (built, 8 Dec 2026):** the photo and video step: the photo is picked, cropped square in the
  app (a JPEG of at most 1080 px) and sent straight to the bucket; the video is checked in the app
  (MP4 or MOV, up to 100 MB and 60 seconds) and sent the same way, with its progress shown; either can
  be replaced or removed, and the video watched.
- **B3a (built, 8 Dec 2026):** "Your profile and settings", from the photo at the top of Home and,
  on a computer, the bottom of the side menu. Profile rows open the set-up steps without the step
  count or Skip (photo and video, sports, rates, weekly hours) and the booking page. Each lesson rule
  (cancellation window, hours before or the night before; minimum notice; travel time; weather step;
  reschedule requests) opens a sheet that saves a choice at once and shows the API's sentence for it.
  The distance surcharges sheet saves the tiers, where trips start and the no-trip choice together;
  the tags save as they are ticked. Sign out is at the bottom.
- **B3b (built, 8 Dec 2026):** Settings' Rates: each sport's rate (a sport without one opens the Rate
  step), and the price sheet to change it. The coach types the new rate, sees what it does to each
  recurring class (and any rise it replaces), chooses new bookings only, all classes or some (ticked),
  and, when a rise reaches a class, its start day (from the earliest the API allows). Saving shows the
  API's sentences on Rates. Below, the planned rises, each with "Call off" after a confirmation.

Travel time and minimum notice are saved in A1 but only shape what students can book, so they are
applied on the student pages: minimum notice from slice 7, travel time from 11 Dec 2026 (shortened
slots are priced pro rata). The coach's own pickers don't use them: a coach can still put lessons back to back.
