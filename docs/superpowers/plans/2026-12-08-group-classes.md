# Group classes: plan (8 Dec 2026)

Spec: `docs/requirements.md`, "Group classes" and "New lesson button". Joshua's answers of 8 Dec 2026
are written there; the points marked Recommended are built as written and confirmed with him as they
come up.

## Pieces

| Piece | What it is | Done when |
|---|---|---|
| G1 | Server, coach side of a one-off class: the `group_classes` and `group_class_places` tables, creating a class with its rates by class size, checking its time, the class's details and what to share (`hicoach.app/g/CODE`) | The endpoints under `/api/v1/coach/group_classes` are documented in `docs/api/README.md` and tested |
| G2 | The link page `/g/CODE`: a student reads the class, signs in and joins (themself, or a parent for one or more children); the class holds the coach's time once one student has confirmed; the coach is told | A student can join a class on the test site without paying |
| G3 | (Done: the form, the share sheet and the class screen in PR 70; Schedule and Home next.) The app: New lesson starts with "Lesson" or "Group class", the class form, the share sheet, classes in Schedule and Home, a class details screen | A coach can create and share a class from the phone and the desktop web app |
| G4 | Weekly repeating classes: one link, "Every week" or "Just this week" for the student | A weekly class makes its weeks like a series does |
| G5 | A student leaves a class, the coach cancels one, and a coach's holiday over a class. "Needs at least N students": the check the night before that cancels a class too small to run; a settings screen for the coach's usual rates by class size (built 11 Dec 2026, in Settings, Rates) | The job runs and both are tested |
| G6 | A student starts a class (built 11 Dec 2026; the distance charge is split among the group, and the student who started it cancels it for everyone): when booking a time they choose a class size up to the coach's largest, then share the booking as a link for friends to join. Needs the booking page where students pick a time (slice 7) and G5's usual rates | A student can book a class of 4 and a friend can join it |

Added 11 Dec 2026, after Joshua's answers (spec, "Paying for a class, the waiting list, finding a class
and subscriptions"). Each piece is its own pull request, in this order:

| Piece | What it is | Done when |
|---|---|---|
| G7 | The coach's new reasons for cancelling a class: "Weather" and "I'm not able to make it", with its optional why (built 11 Dec 2026) | A class asks what a lesson asks, and the students see the why |
| G8 | Paying per class, server and link page (built 11 Dec 2026): joining needs a saved card; each place holds the most it could cost 6 days before; the real price is charged when the class ends; the coach's earning; a declined card gives up the place; leaving early, the coach cancelling and weather before the start let the hold go | On the test site, three students join, and each is charged the price for three |
| G9 | Cancelling late and weather partway (built 11 Dec 2026): the late canceller pays; the coach is asked whether they still count; weather stopping a class charges the time played by the coach's weather step | Both are tested to the cent, with no answer from the coach as well |
| G10 | The waiting list (built 11 Dec 2026): joining it, leaving it, and the first in line getting a place that opens (the late canceller not paying when their place is taken came with G9) | A place given up in a full class goes to the next in line, who has been told beforehand how it works |
| G11 | (Built 11 Dec 2026; "Find a coach" comes with slice 11) "Only people with the link" or "Anyone", what students need first, the group class section on the coach's booking page, and hiding a class from a student | An "Anyone" class shows on the booking page, except to a student it is hidden from |
| G12 | Monthly subscriptions, with a package's fee (built 11 Dec 2026; dropped by Joshua the same day, to be taken out) | A student pays monthly for a weekly class, and a class the coach cancels comes off the next month |
| G13 | Take out monthly subscriptions (decided 11 Dec 2026; not started) | Nobody can pay for a class by the month, and money records already made are kept |
| G14 | The waiting list's two choices, "Join automatically" and "Tell me when there's a place" (decided 11 Dec 2026; not started) | Each choice does what the spec says, and automatic joining stops 3 hours before the class |

G8 comes before G9 to G12, because each of them needs a place to be paid for. The classes in "Find a
coach" come with slice 11.

## Calls made in G1

- A class reuses the lesson link's time rules: it starts on the hour or half hour, runs 30 minutes to
  3 hours, and is refused for a time a confirmed lesson, a series or a holiday takes. Outside the
  weekly hours or busy in Google Calendar only warns.
- Rates are kept on the class as the coach typed them (`{"1": 10000, "2": 6000}`). The class needs a
  rate for every size from "Needs at least N" to its capacity (Joshua, 8 Dec 2026: the largest size
  with a rate is the most a class takes); a capacity not sent is the largest size with a rate.
- A new class starts with the rates, size and minimum of the coach's last class in that sport, else
  the sport's hourly rate for one student. Since G5's usual rates (11 Dec 2026), those come first.
- The link's code is the lesson link's kind (10 characters, shown as two groups of five), at `g/`
  instead of `l/`.
- `group_class_places` is made now, empty until G2, so "0 of 6 joined" is counted, not made up.
