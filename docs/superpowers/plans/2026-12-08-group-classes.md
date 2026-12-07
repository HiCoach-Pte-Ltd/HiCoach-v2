# Group classes: plan (8 Dec 2026)

Spec: `docs/requirements.md`, "Group classes" and "New lesson button". Joshua's answers of 8 Dec 2026
are written there; the points marked Recommended are built as written and confirmed with him as they
come up.

## Pieces

| Piece | What it is | Done when |
|---|---|---|
| G1 | Server, coach side of a one-off class: the `group_classes` and `group_class_places` tables, creating a class with its rates by class size, checking its time, the class's details and what to share (`hicoach.app/g/CODE`) | The endpoints under `/api/v1/coach/group_classes` are documented in `docs/api/README.md` and tested |
| G2 | The link page `/g/CODE`: a student reads the class, signs in and joins (themself, or a parent for one or more children); the class holds the coach's time once one student has confirmed; the coach is told | A student can join a class on the test site without paying |
| G3 | The app: New lesson starts with "Lesson" or "Group class", the class form, the share sheet, classes in Schedule and Home, a class details screen | A coach can create and share a class from the phone and the desktop web app |
| G4 | Weekly repeating classes: one link, "Every week" or "Just this week" for the student | A weekly class makes its weeks like a series does |
| G5 | "Needs at least N students": the check 24 hours before that cancels a class too small to run; a settings screen for the coach's usual rates by class size | The job runs and both are tested |

Later, with their own slices: paying to join (slice 4), monthly subscriptions, late-cancel, no-show and
weather charges for classes, a waiting list.

## Calls made in G1

- A class reuses the lesson link's time rules: it starts on the hour or half hour, runs 30 minutes to
  3 hours, and is refused for a time a confirmed lesson, a series or a holiday takes. Outside the
  weekly hours or busy in Google Calendar only warns.
- Rates are kept on the class as the coach typed them (`{"1": 10000, "2": 6000}`); a size with no rate
  takes the nearest smaller size's rate, so there must be a rate at or under "Needs at least N".
- A new class starts with the rates, size and minimum of the coach's last class in that sport, else
  the sport's hourly rate for one student. The usual-rates settings screen is G5.
- The link's code is the lesson link's kind (10 characters, shown as two groups of five), at `g/`
  instead of `l/`.
- `group_class_places` is made now, empty until G2, so "0 of 6 joined" is counted, not made up.
