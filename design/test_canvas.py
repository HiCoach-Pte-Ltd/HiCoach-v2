"""Checks the HiCoach app Design canvas (design/canvas/project).

Run from the repo root: python3 -m unittest design.test_canvas -v
"""
import json
import re
import tempfile
import unittest
from html.parser import HTMLParser
from pathlib import Path

from design.test_design import (COLOUR_FUNCS, HEX, NAMED_COLOURS, VOID, parse_html,
                                visible_html_text)

ROOT = Path(__file__).resolve().parent.parent
CANVAS = ROOT / "design" / "canvas" / "project"
DS_COPY = CANVAS / "ds" / "hicoach"
SYSTEM = ROOT / "design" / "system" / "project"

# Area 1, journey 1 (Task 3). Later tasks extend these lists.
JOURNEY_1 = [
    "SignIn.dc.html", "Setup-path.dc.html", "Setup-hours.dc.html",
    "Invite-choose.dc.html", "Invite-students.dc.html", "Invite-share.dc.html",
]
# Area 1, 1.2 Home (Task 4): a v1 coach with history, then a brand-new coach on day one.
HOME = ["Home.dc.html", "Home-new-coach.dc.html"]
# Area 1, 1.3 to 1.5 (Task 5): schedule, lesson details and requests, in the row's order.
SCHEDULE = [
    "Schedule-week.dc.html", "Schedule-day.dc.html", "Requests.dc.html", "Requests-priya.dc.html",
    "Requests-accept-sheet.dc.html", "Lesson-details.dc.html", "Series-edit-sheet.dc.html",
    "Cancel-reason-sheet.dc.html", "Late-cancel-waive.dc.html",
]
# the screens with the coach tab bar on the Schedule tab
SCHEDULE_TABS = ["Schedule-week.dc.html", "Schedule-day.dc.html", "Requests.dc.html", "Requests-priya.dc.html"]
# James Wu and Priya Lim (one stack, both want Tue 15 Dec, 6:00 pm), Sarah Koh and Alex Tan. The
# backend counts each request (docs/api/examples/coach_requests.json).
WAITING_REQUESTS = 4
# Area 1, 1.6 and 1.7 (Task 6): reschedule, then a lesson created and sent as a link, in the row's order;
# Task 8 adds the accepted reschedule at the end of the row.
LINKS = [
    "Reschedule-pick.dc.html", "Reschedule-sent.dc.html", "New-lesson.dc.html", "Link-share.dc.html",
    "Link-waiting.dc.html", "Link-waiting-new-student.dc.html", "Link-confirmed.dc.html",
    "Reschedule-accepted.dc.html",
]
# Area 1, 1.9 and 1.10 (Task 7): a coach holiday (dates, review, the short-notice variant, done),
# then connecting Google Calendar, in the row's order.
HOLIDAYS = [
    "Holiday-dates.dc.html", "Holiday-review.dc.html", "Holiday-review-short-notice.dc.html",
    "Holiday-done.dc.html", "Calendar-connect.dc.html",
]
REQUIRED_BOARDS = ["Main.dc.html"] + JOURNEY_1 + HOME + SCHEDULE + LINKS + HOLIDAYS

# The four clickable journeys (Task 8): each board links to the next. The second item names the control a
# coach would really tap; for a step that waits on the other person, the waiting card is the link.
JOURNEYS = [
    [("SignIn.dc.html", "Continue with Google"), ("Setup-path.dc.html", "Invite your students"),
     ("Invite-choose.dc.html", None), ("Invite-students.dc.html", "Send to Marcus Tan on WhatsApp"),
     ("Invite-share.dc.html", None)],
    [("New-lesson.dc.html", "primary"), ("Link-share.dc.html", "WhatsApp"),
     ("Link-waiting.dc.html", "Waiting for Lisa Moh to confirm"), ("Link-confirmed.dc.html", None)],
    [("Lesson-details.dc.html", "Reschedule"), ("Series-edit-sheet.dc.html", "This lesson only"),
     ("Reschedule-pick.dc.html", "primary"), ("Reschedule-sent.dc.html", "stands until Lisa answers"),
     ("Reschedule-accepted.dc.html", None)],
    [("Holiday-dates.dc.html", "primary"), ("Holiday-review.dc.html", "Set holiday and cancel 2 lessons"),
     ("Holiday-done.dc.html", None)],
]
COACH_TABS = ["Home", "Schedule", "Students", "Messages", "Wallet"]

SUPPORT_LINE = '<script src="./support.js"></script>'
STYLESHEETS = ["ds/hicoach/tokens.css", "ds/hicoach/components/bundle.css"]
READY_MESSAGE = re.compile(
    r"Hi ([A-Z][a-z]+), I've moved my bookings to HiCoach\. "
    r"Book your next lesson with me here: (hicoach\.app/\S+)")
NAME_SEGMENT = re.compile(r"^[A-Za-z0-9][A-Za-z0-9.-]*$")

# Main.dc.html's rendered content height at 1280 px wide, so its canvas frame never clips it.
# Re-measure after changing Main: render it in Chromium at a 1280 x 720 viewport (support.js
# dropped, <x-dc>/<helmet> unwrapped) and read
# document.querySelector('body > div').getBoundingClientRect().height. Measured 5 Dec 2026: 922;
# 910 after the journey cards got their links (Task 8). The frame stays 922 so the rows below don't move.
MAIN_CONTENT_HEIGHT = 910
ROW_GAP = 120     # between Main's frame and the row's title note, and between rows
TITLE_ABOVE = 300  # the note sits this far above its row (at least 223)


def index():
    return json.loads((CANVAS / "canvas.json").read_text(encoding="utf-8"))


def artboards():
    return sorted(CANVAS.glob("**/*.dc.html"))


def board_text(name):
    return (CANVAS / name).read_text(encoding="utf-8")


def visible(name):
    return visible_html_text(board_text(name))


def nodes(name):
    return list(parse_html(board_text(name)).descendants())


def root_requests(root):
    """The request cards on a board, in the order they are drawn."""
    return [n for n in root.descendants() if n.attrs.get("data-role") == "request"]


DAYS = ("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun")


def minutes(clock):
    """'8:00 pm' -> minutes after midnight."""
    h, m, half = re.match(r"(\d{1,2}):(\d{2}) ([ap]m)$", clock).groups()
    return (int(h) % 12 + (12 if half == "pm" else 0)) * 60 + int(m)


def weekly_hours():
    """Daniel's weekly hours as Setup-hours.dc.html draws them: {"Mon": [(start, end), ...], ...}."""
    text = visible("Setup-hours.dc.html")
    text = text[text.index("Mon "):text.index("Connect Google Calendar")]
    hours = {}
    for day, rest in re.findall(r"\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)\b(.*?)(?=\b(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun)\b|$)", text):
        hours[day] = [(minutes(a), minutes(b))
                      for a, b in re.findall(r"(\d{1,2}:\d{2} [ap]m) – (\d{1,2}:\d{2} [ap]m)", rest)]
    return hours


def inside_hours(hours, day, start, length=60):
    return any(a <= minutes(start) and minutes(start) + length <= b for a, b in hours[day])


# The boards that show a lesson, a slot or a proposed time (Important 1, final review): each must
# yield at least one time to the hours check.
TIMED_BOARDS = [
    "SignIn.dc.html", "Home.dc.html", "Schedule-week.dc.html", "Schedule-day.dc.html", "Requests.dc.html",
    "Requests-priya.dc.html", "Requests-accept-sheet.dc.html",
    "Lesson-details.dc.html", "Series-edit-sheet.dc.html", "Cancel-reason-sheet.dc.html",
    "Late-cancel-waive.dc.html", "Reschedule-pick.dc.html", "Reschedule-sent.dc.html", "New-lesson.dc.html",
    "Link-share.dc.html", "Link-waiting.dc.html", "Link-waiting-new-student.dc.html", "Link-confirmed.dc.html",
    "Reschedule-accepted.dc.html", "Holiday-review.dc.html", "Holiday-review-short-notice.dc.html",
]
DATED_TIME = re.compile(r"\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun) \d{1,2} (?:Dec|Jan), (\d{1,2}:\d{2} [ap]m)")
# Not lesson times: a deadline ("by Wed 16 Dec, 7:00 am"), when something happened ("cancelled at 8:30 am"),
# and the moment the short-notice variant is set ("If you set it now, Sun 13 Dec, 8:00 pm").
NOT_A_LESSON = re.compile(r"(?:\bby|\bat|\bnow,|\bSet)\s*$")


def dated_times(text):
    """Lesson times written with their date ("Wed 16 Dec, 8:00 am"), as (day, start, minutes)."""
    out = []
    for m in DATED_TIME.finditer(text):
        if NOT_A_LESSON.search(text[:m.start()]):
            continue
        out.append((m.group(1), m.group(2), 60))
    return out


def lesson_times():
    """{board: [(day, start, minutes), ...]} for every lesson, slot, proposed time or busy block drawn."""
    found = {}
    for path in artboards():
        name = path.name
        if name in ("Main.dc.html", "Setup-hours.dc.html"):
            continue
        times = dated_times(visible(name))
        root = parse_html(path.read_text(encoding="utf-8"))
        all_nodes = list(root.descendants())
        # lesson cards on a board that shows one day: Home, Schedule-day and SignIn are Saturday;
        # the new-student board is Thursday
        day = {"Home.dc.html": "Sat", "Schedule-day.dc.html": "Sat", "SignIn.dc.html": "Sat",
               "Link-waiting-new-student.dc.html": "Thu"}.get(name)
        if day:
            times += [(day, n.all_text(), 60) for n in all_nodes if "hc-lesson-card__start" in n.classes()]
        # schedule rows: the date is on the row, the time in its first column
        for n in all_nodes:
            if n.attrs.get("data-role") in ("lesson", "busy"):
                m = re.match(r"(Mon|Tue|Wed|Thu|Fri|Sat|Sun) \d{1,2}(?: \w+)? (\d{1,2}:\d{2} [ap]m)", n.all_text())
                if m:
                    until = re.search(r"Until (\d{1,2}:\d{2} [ap]m)", n.all_text())
                    length = minutes(until.group(1)) - minutes(m.group(2)) if until else 60
                    times.append((m.group(1), m.group(2), length))
        # the slots offered on the chosen day of a picker
        chosen = [n.attrs["aria-label"].split()[0] for n in all_nodes
                  if "hc-daystrip__day" in n.classes() and n.attrs.get("aria-pressed") == "true"]
        for n in all_nodes:
            if "hc-slot" in n.classes() and chosen and n.attrs.get("data-role") == "slot":
                times.append((chosen[0], re.match(r"\d{1,2}:\d{2} [ap]m", n.all_text()).group(0), 60))
        # a lesson being made: the Date and Time pickers ("Wed 16 Dec", "8:00 am to 9:00 am · 1 hr")
        picked = {}
        for n in all_nodes:
            if "hc-picker__body" in n.classes():
                label = [d.all_text() for d in n.descendants() if "hc-picker__label" in d.classes()]
                value = [d.all_text() for d in n.descendants() if "hc-picker__value" in d.classes()]
                if label and value:
                    picked[label[0]] = value[0]
        if "Date" in picked and "Time" in picked:
            m = re.match(r"(\d{1,2}:\d{2} [ap]m) to (\d{1,2}:\d{2} [ap]m)", picked["Time"])
            times.append((picked["Date"].split()[0], m.group(1), minutes(m.group(2)) - minutes(m.group(1))))
        # a series request ("Every Wed" … "7:00 pm · 1 hr")
        for n in all_nodes:
            if n.attrs.get("data-role") == "request":
                m = re.search(r"Every (Mon|Tue|Wed|Thu|Fri|Sat|Sun) (\d{1,2}:\d{2} [ap]m)", n.all_text())
                if m:
                    times.append((m.group(1), m.group(2), 60))
        if times:
            found[name] = times
    return found


class StrictTags(HTMLParser):
    """Every non-void element is closed explicitly, in order."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.stack, self.errors = [], []

    def handle_starttag(self, tag, attrs):
        if tag not in VOID:
            self.stack.append((tag, self.getpos()))

    def handle_endtag(self, tag):
        if tag in VOID:
            self.errors.append(f"end tag for void <{tag}> at {self.getpos()}")
        elif not self.stack or self.stack[-1][0] != tag:
            top = self.stack[-1] if self.stack else None
            self.errors.append(f"</{tag}> at {self.getpos()} closes {top}")
        else:
            self.stack.pop()


class CanvasIndexTests(unittest.TestCase):
    def test_required_boards(self):
        boards = index()["boards"]
        for name in REQUIRED_BOARDS:
            self.assertIn(name, boards)
            self.assertTrue((CANVAS / name).is_file(), name)

    def test_every_board_has_its_file(self):
        idx = index()
        boards, order = idx["boards"], idx["order"]
        self.assertEqual(sorted(order), sorted(boards), "order lists every board once")
        self.assertEqual(len(order), len(set(order)))
        self.assertEqual(order[0], "Main.dc.html")
        for name in boards:
            self.assertTrue((CANVAS / name).is_file(), name)
            for seg in name[: -len(".dc.html")].split("/"):
                self.assertRegex(seg, NAME_SEGMENT, name)
        on_disk = {str(p.relative_to(CANVAS)) for p in artboards()}
        self.assertEqual(on_disk, set(boards), "every artboard file is on the canvas")

    def test_index_shape(self):
        idx = index()
        self.assertEqual(idx["v"], 3)
        self.assertEqual(idx["createdOnFiles"]["v"], 1)
        self.assertEqual(idx["title"], "HiCoach app")
        self.assertEqual(idx["launch"], {"view": "canvas", "page": "coach-core"})
        self.assertIn({"id": "coach-core", "name": "1 · Coach core"}, idx["pages"])
        ds = idx["designSystems"]
        self.assertEqual(len(ds), 1)
        self.assertEqual(ds[0]["title"], "HiCoach")
        self.assertEqual(ds[0]["namespace"], "hicoach")
        self.assertEqual(ds[0]["artifact"], "https://claude.ai/artifact/Wt7V7WFQELdyeddMNE7CZ2")
        self.assertIn("version", ds[0])
        self.assertTrue(ds[0]["copiedAt"])

    def test_layout(self):
        boards = index()["boards"]
        main = boards["Main.dc.html"]
        self.assertEqual((main["x"], main["y"], main["w"]), (0, 0, 1280))
        self.assertEqual(main["expand"], "fill")
        self.assertEqual(main["page"], "coach-core")
        self.assertLessEqual(MAIN_CONTENT_HEIGHT, main["h"], "Main's frame clips its content")
        note_y = main["y"] + main["h"] + ROW_GAP
        row_y = note_y + TITLE_ABOVE
        x = 0
        for name in JOURNEY_1:
            b = boards[name]
            self.assertEqual((b["x"], b["y"], b["w"], b["h"]), (x, row_y, 390, 844), name)
            self.assertEqual(b["page"], "coach-core", name)
            self.assertTrue(b.get("title"), name)
            self.assertNotIn("expand", b, name)
            x += 390 + 80
        notes = [n for n in index()["notes"].values() if n["text"] == "Journey 1 · New coach: first invite"]
        self.assertEqual(len(notes), 1)
        note = notes[0]
        self.assertEqual((note["x"], note["y"], note["kind"]), (0, note_y, "title1"))
        self.assertGreater(note["y"], main["y"] + main["h"], "the note is below Main")
        self.assertGreaterEqual(row_y - note["y"], 223, "the note is at least 223 px above its row")
        self.assertEqual(note["maxW"], 6 * 390 + 5 * 80)

        # the Home row sits under journey 1's row: its note 120 px below, the phones 300 px lower
        home_note_y = row_y + 844 + ROW_GAP
        home_row_y = home_note_y + TITLE_ABOVE
        x = 0
        for name in HOME:
            b = boards[name]
            self.assertEqual((b["x"], b["y"], b["w"], b["h"]), (x, home_row_y, 390, 844), name)
            self.assertEqual(b["page"], "coach-core", name)
            self.assertTrue(b.get("title"), name)
            self.assertNotIn("expand", b, name)
            x += 390 + 80
        homes = [n for n in index()["notes"].values() if n["text"] == "Home"]
        self.assertEqual(len(homes), 1)
        home = homes[0]
        self.assertEqual((home["x"], home["y"], home["kind"]), (0, home_note_y, "title1"))
        self.assertEqual(home["maxW"], 2 * 390 + 80)

        # the schedule row sits under the Home row; only a screen drawn at full content height is taller
        sched_note_y = home_row_y + 844 + ROW_GAP
        sched_row_y = sched_note_y + TITLE_ABOVE
        x = 0
        for name in SCHEDULE:
            b = boards[name]
            self.assertEqual((b["x"], b["y"], b["w"]), (x, sched_row_y, 390), name)
            self.assertGreaterEqual(b["h"], 844, name)
            self.assertEqual(b["page"], "coach-core", name)
            self.assertTrue(b.get("title"), name)
            self.assertNotIn("expand", b, name)
            x += 390 + 80
        scheds = [n for n in index()["notes"].values()
                  if n["text"] == "Schedule, lesson details and requests · journey 3 starts at Lesson details"]
        self.assertEqual(len(scheds), 1)
        sched = scheds[0]
        self.assertEqual((sched["x"], sched["y"], sched["kind"]), (0, sched_note_y, "title1"))
        self.assertEqual(sched["maxW"], 9 * 390 + 8 * 80)

        # the reschedule and lesson-link row sits under the schedule row's tallest board
        links_note_y = sched_row_y + max(boards[n]["h"] for n in SCHEDULE) + ROW_GAP
        links_row_y = links_note_y + TITLE_ABOVE
        x = 0
        for name in LINKS:
            b = boards[name]
            self.assertEqual((b["x"], b["y"], b["w"]), (x, links_row_y, 390), name)
            self.assertGreaterEqual(b["h"], 844, name)
            self.assertEqual(b["page"], "coach-core", name)
            self.assertTrue(b.get("title"), name)
            self.assertNotIn("expand", b, name)
            x += 390 + 80
        self.assertEqual((boards["Reschedule-accepted.dc.html"]["x"], boards["Reschedule-accepted.dc.html"]["y"]),
                         (3290, 6215), "the accepted reschedule ends the links row")
        links = [n for n in index()["notes"].values()
                 if n["text"] == "Journeys 2 and 3 · Lesson links and rescheduling"]
        self.assertEqual(len(links), 1)
        note = links[0]
        self.assertEqual((note["x"], note["y"], note["kind"]), (0, links_note_y, "title1"))
        self.assertGreaterEqual(links_row_y - note["y"], 223)
        self.assertEqual(note["maxW"], 8 * 390 + 7 * 80)

        # the holidays and calendar row sits under the links row's tallest board (New-lesson)
        hol_note_y = links_row_y + max(boards[n]["h"] for n in LINKS) + ROW_GAP
        hol_row_y = hol_note_y + TITLE_ABOVE
        self.assertEqual((hol_note_y, hol_row_y), (8227, 8527))
        x = 0
        for name in HOLIDAYS:
            b = boards[name]
            self.assertEqual((b["x"], b["y"], b["w"]), (x, hol_row_y, 390), name)
            self.assertGreaterEqual(b["h"], 844, name)
            self.assertEqual(b["page"], "coach-core", name)
            self.assertTrue(b.get("title"), name)
            self.assertNotIn("expand", b, name)
            x += 390 + 80
        self.assertEqual(boards["Holiday-review-short-notice.dc.html"]["title"],
                         "Holiday review · if set Sun 13 Dec, 8:00 pm (variant, full content height)")
        hols = [n for n in index()["notes"].values() if n["text"] == "Journey 4 · Holiday, and Google Calendar"]
        self.assertEqual(len(hols), 1)
        note = hols[0]
        self.assertEqual((note["x"], note["y"], note["kind"]), (0, hol_note_y, "title1"))
        self.assertGreaterEqual(hol_row_y - note["y"], 223)
        self.assertEqual(note["maxW"], 5 * 390 + 4 * 80)

    def test_rows_and_notes_do_not_overlap(self):
        idx = index()
        frames = [(n, b["x"], b["y"], b["x"] + b["w"], b["y"] + b["h"]) for n, b in idx["boards"].items()]
        for i, (a, ax0, ay0, ax1, ay1) in enumerate(frames):
            for b, bx0, by0, bx1, by1 in frames[i + 1:]:
                apart = ax1 <= bx0 or bx1 <= ax0 or ay1 <= by0 or by1 <= ay0
                self.assertTrue(apart, f"{a} overlaps {b}")
        for key, note in idx["notes"].items():
            row = [b for b in idx["boards"].values()
                   if b["y"] > note["y"] and note["x"] <= b["x"] < note["x"] + note["maxW"]]
            self.assertTrue(row, f"{key} titles no row")
            row_y = min(b["y"] for b in row)
            self.assertGreaterEqual(row_y - note["y"], 223, f"{key} is at least 223 px above its row")
            above = [b for b in idx["boards"].values() if b["y"] < row_y]
            self.assertGreater(note["y"], max(b["y"] + b["h"] for b in above), f"{key} sits below the row above")

    def test_main_preview_matches_frame(self):
        props = re.search(r"data-props='([^']*)'", board_text("Main.dc.html")).group(1)
        main = index()["boards"]["Main.dc.html"]
        self.assertEqual(json.loads(props)["$preview"], {"width": main["w"], "height": main["h"]})

    def test_linked_boards_are_interactive(self):
        boards = index()["boards"]
        for name, b in boards.items():
            hrefs = [n.attrs.get("href", "") for n in nodes(name) if n.tag == "a"]
            linked = any(h.endswith(".dc.html") for h in hrefs)
            self.assertEqual(bool(b.get("is_interactive")), linked, name)

    def test_journeys_link_through(self):
        boards = index()["boards"]
        for journey in JOURNEYS:
            for (name, control), (nxt, _) in zip(journey, journey[1:]):
                links = [n for n in nodes(name) if n.tag == "a" and n.attrs.get("href") == nxt]
                self.assertTrue(links, f"{name} links to {nxt}")
                self.assertTrue(boards[name].get("is_interactive"), f"{name} is interactive")
                if control == "primary":
                    self.assertTrue([a for a in links if "hc-btn--primary" in a.classes()],
                                    f"{name}: the primary button links to {nxt}")
                elif control:
                    self.assertTrue([a for a in links if control in a.all_text()
                                     or control == a.attrs.get("aria-label")],
                                    f"{name}: {control!r} links to {nxt}")
        # Main starts each journey at its first board, and none is still "not drawn"
        hrefs = [n.attrs.get("href") for n in nodes("Main.dc.html") if n.tag == "a"]
        for journey in JOURNEYS:
            self.assertIn(journey[0][0], hrefs)
        self.assertNotIn("Not drawn yet", visible("Main.dc.html"))
        self.assertTrue(boards["Main.dc.html"].get("is_interactive"))


class ArtboardTests(unittest.TestCase):
    def test_skeleton(self):
        for path in artboards():
            name = path.name
            html = path.read_text(encoding="utf-8")
            self.assertTrue(html.startswith("<!doctype html>\n<html lang=\"en\">"), name)
            self.assertEqual(html.count(SUPPORT_LINE), 1, name)
            links = re.findall(r'<link rel="stylesheet" href="([^"]+)">', html)
            self.assertEqual(links, STYLESHEETS, name)
            self.assertRegex(html, r"<title>[^<]{3,40}</title>", name)
            self.assertEqual(html.count("<x-dc>"), 1, name)
            self.assertEqual(html.count("</x-dc>"), 1, name)
            self.assertRegex(html, r"<script type=\"text/x-dc\" data-dc-script data-props='[^']*'>"
                                   r"\s*class Component extends DCLogic \{", name)
            props = re.search(r"data-props='([^']*)'", html).group(1)
            preview = json.loads(props)["$preview"]
            b = index()["boards"][name]
            self.assertEqual((preview["width"], preview["height"]), (b["w"], b["h"]), name)
            self.assertIsNone(re.search(r"<(iframe|object|embed)\b", html, re.I), name)
            self.assertIsNone(re.search(r"(src|href)=\"(https?:)?//", html), f"{name}: network")
            markup = html.split("<x-dc>", 1)[1].split("</x-dc>", 1)[0]
            self.assertNotIn("{{", markup, f"{name}: copy is literal markup, not holes")

    def test_markup_is_strict(self):
        for path in artboards():
            html = path.read_text(encoding="utf-8")
            parser = StrictTags()
            parser.feed(html)
            parser.close()
            self.assertEqual(parser.errors, [], path.name)
            self.assertEqual(parser.stack, [], f"{path.name}: unclosed {parser.stack}")
            for tag in re.findall(r"<[a-zA-Z][^<>]*>", html):
                unquoted = re.search(r"\s[a-zA-Z-:]+=(?![\"'])", tag)
                self.assertIsNone(unquoted, f"{path.name}: unquoted attribute in {tag[:80]}")

    def test_phone_roots_are_fixed_and_page_is_fluid(self):
        for path in artboards():
            root = [n for n in parse_html(path.read_text(encoding="utf-8")).descendants() if n.tag == "x-dc"][0]
            divs = [c for c in root.children if c.tag != "helmet"]
            self.assertEqual(len(divs), 1, path.name)
            style = divs[0].attrs.get("style", "")
            if path.name == "Main.dc.html":
                self.assertNotRegex(style, r"(?<!max-)width:\s*\d+px", path.name)
            else:
                board = index()["boards"][path.name]
                self.assertIn("width: 390px", style, path.name)
                self.assertIn(f"height: {board['h']}px", style, path.name)
                self.assertIn("overflow: hidden", style, path.name)
                if board["h"] != 844:
                    # a screen taller than one phone is drawn at full content height and says so
                    self.assertGreater(board["h"], 844, path.name)
                    self.assertIn("full content height", board["title"], path.name)

    def test_artboards_use_design_system_only(self):
        for path in artboards():
            name = path.name
            html = path.read_text(encoding="utf-8")
            self.assertIsNone(HEX.search(html), f"{name}: hex colour {HEX.search(html)}")
            self.assertIsNone(COLOUR_FUNCS.search(html), f"{name}: colour function")
            self.assertNotIn("rgb(", html, name)
            styles = re.findall(r'\sstyle="([^"]*)"', html)
            styles += re.findall(r"<style[^>]*>(.*?)</style>", html, flags=re.S)
            for style in styles:
                bare = re.sub(r"var\(--[A-Za-z0-9_.-]+\)", " ", style)
                self.assertNotIn("var(", bare, f"{name}: var() fallback")
                for prop, value in re.findall(r"([a-z-]+)\s*:\s*([^;]+)", bare):
                    if prop in ("font-family",):
                        continue
                    words = {w.lower() for w in re.findall(r"[A-Za-z]+", value)}
                    self.assertFalse(words & NAMED_COLOURS, f"{name}: {prop}: {value}")
            for attr, value in re.findall(r'\b(fill|stroke)="([^"]*)"', html):
                self.assertIn(value, ("none", "currentColor"), f"{name}: {attr}={value}")

    def test_icons_are_line_svgs(self):
        for path in artboards():
            html = path.read_text(encoding="utf-8")
            for svg in re.findall(r"<svg\b[^>]*>", html):
                self.assertIn('aria-hidden="true"', svg, path.name)
                if 'class="brand-mark"' in svg:  # the HiCoach, Google and Apple marks
                    self.assertIn('fill="currentColor"', svg, path.name)
                    continue
                for attr in ('stroke="currentColor"', 'stroke-width="1.8"', 'stroke-linecap="round"',
                             'stroke-linejoin="round"', 'viewBox="0 0 24 24"', 'fill="none"'):
                    self.assertIn(attr, svg, f"{path.name}: {svg[:90]}")
            emoji = re.compile("[\U0001F300-\U0001FAFF☀-➿⭐⭕]")
            self.assertIsNone(emoji.search(visible_html_text(html)), path.name)

    def test_controls_are_labelled(self):
        for path in artboards():
            for n in parse_html(path.read_text(encoding="utf-8")).descendants():
                if n.tag in ("button", "a"):
                    self.assertTrue(n.all_text() or n.attrs.get("aria-label"),
                                    f"{path.name}: unlabelled <{n.tag}>")
                if n.tag == "a":
                    self.assertTrue(n.attrs.get("href"), f"{path.name}: <a> without href")
                    self.assertFalse(any(d.tag in ("button", "input") for d in n.descendants()),
                                     f"{path.name}: control inside a link")
                if n.tag == "img":
                    self.assertIn("alt", n.attrs, path.name)
                if n.tag == "input":
                    self.assertTrue(n.attrs.get("id") or n.attrs.get("aria-label"), path.name)

    def test_rows_use_the_system_divider(self):
        for path in artboards():
            for n in parse_html(path.read_text(encoding="utf-8")).descendants():
                if "hc-row" in n.classes():
                    self.assertNotRegex(n.attrs.get("style", ""), r"border(-top)?\s*:",
                                        f"{path.name}: rows get their divider from hc-list")

    def test_links_and_files_resolve(self):
        for path in artboards():
            for n in parse_html(path.read_text(encoding="utf-8")).descendants():
                ref = n.attrs.get("href") if n.tag in ("a", "link") else n.attrs.get("src") if n.tag == "img" else None
                if not ref or ref.startswith("#"):
                    continue
                self.assertTrue((path.parent / ref).is_file(), f"{path.name}: {ref}")
            for label in re.findall(r'<label[^>]*\bfor="([^"]+)"', path.read_text(encoding="utf-8")):
                self.assertIn(f'id="{label}"', path.read_text(encoding="utf-8"), path.name)

    def test_type_comes_from_the_system(self):
        # Every text size is one of the nine brand type styles (the type classes in tokens.css) or a
        # component's own: an artboard sets no font-size of its own, so nothing lands below 12px
        for path in artboards():
            html = path.read_text(encoding="utf-8")
            styles = re.findall(r'\sstyle="([^"]*)"', html)
            styles += re.findall(r"<style[^>]*>(.*?)</style>", html, flags=re.S)
            for style in styles:
                self.assertNotRegex(style, r"(?i)font-size\s*:", f"{path.name}: inline font-size in {style[:90]!r}")
                for value in re.findall(r"(?i)(?<![-\w])font\s*:\s*([^;]+)", style):
                    self.assertEqual(value.strip(), "inherit", f"{path.name}: font shorthand {value!r}")

    def test_controls_come_from_the_system(self):
        # the controls promoted into the design system are used by class, never redrawn inline
        for path in artboards():
            name = path.name
            for n in parse_html(path.read_text(encoding="utf-8")).descendants():
                if n.attrs.get("role") == "radio":
                    self.assertIn("hc-radio", n.classes(), f"{name}: radio rows are hc-radio")
                if n.attrs.get("role") == "switch":
                    self.assertIn("hc-switch", n.classes(), f"{name}: switches are hc-switch")
                if n.attrs.get("data-role") == "slot":
                    self.assertIn("hc-slot", n.classes(), f"{name}: time slots are hc-slot")
                if n.attrs.get("data-role") == "day":
                    self.assertIn("hc-daystrip__day", n.classes(), f"{name}: day strips are hc-daystrip")
                if n.attrs.get("data-role") == "confirm" or (
                        n.tag in ("a", "button") and "var(--danger)" in n.attrs.get("style", "")):
                    self.assertTrue("hc-btn--destructive" in n.classes()
                                    or "hc-lesson-actions__item--danger" in n.classes(),
                                    f"{name}: a destructive control comes from the system: {n.all_text()!r}")
            # the lesson action bar (Reschedule, Message, Report rain, Cancel)
            for n in parse_html(path.read_text(encoding="utf-8")).descendants():
                if n.tag in ("a", "button") and n.all_text() == "Report rain":
                    self.assertIn("hc-lesson-actions__item", n.classes(), name)
                    self.assertIn("hc-lesson-actions", n.parent.classes(), name)
        for name in ("Schedule-day.dc.html", "Reschedule-pick.dc.html", "Link-waiting-new-student.dc.html"):
            self.assertTrue([n for n in nodes(name) if "hc-daystrip" in n.classes()], f"{name}: day strip")
        for name in ("Lesson-details.dc.html", "Series-edit-sheet.dc.html", "Cancel-reason-sheet.dc.html",
                     "Link-confirmed.dc.html", "Reschedule-accepted.dc.html", "Reschedule-sent.dc.html"):
            self.assertTrue([n for n in nodes(name) if "hc-lesson-actions" in n.classes()], f"{name}: action bar")

    def test_no_fake_status_bar_or_keyboard(self):
        for path in artboards():
            text = visible_html_text(path.read_text(encoding="utf-8"))
            self.assertNotRegex(text, r"\b\d{1,2}:\d{2}\b(?! ?[ap]m)", f"{path.name}: a bare clock")
            self.assertNotRegex(text, r"\bQ W E R T Y\b|\bqwerty\b", path.name)


class CopyTests(unittest.TestCase):
    def test_copy_rules(self):
        for path in artboards():
            text = visible_html_text(path.read_text(encoding="utf-8"))
            self.assertTrue(text.strip(), path.name)
            self.assertIsNone(re.search(r"\bsessions?\b", text, re.I), path.name)
            self.assertIsNone(re.search(r"\bclass(es)?\b", text, re.I), path.name)
            self.assertNotIn("!", text, path.name)
            self.assertNotRegex(text, r"S\$\s?0(?![0-9])", f"{path.name}: a zero amount")
            self.assertNotRegex(text, r"\$\s?0\.00", path.name)
            self.assertNotRegex(text, r"(?i)\b(earn up to|guaranteed|make S\$)", f"{path.name}: income promise")
            self.assertNotRegex(text, r"(?i)\b(badminton|golf|swimming|football)\b", f"{path.name}: tennis only")
            # a price is whole dollars; what the coach earns from it, after the fee, is not
            for cents in re.findall(r"(?<!You earn )S\$\d[\d,]*(\.\d+)?", text):
                self.assertFalse(cents, f"{path.name}: prices are whole dollars (S$80)")
            for t in re.findall(r"\b\d{1,2}(?::\d{2})?\s?(?:am|pm|AM|PM)\b", text):
                self.assertRegex(t, r"^\d{1,2}:\d{2} (am|pm)$", f"{path.name}: time {t}")

    def test_sentence_case_headings_and_buttons(self):
        proper = {"HiCoach", "Google", "Apple", "WhatsApp", "Daniel", "Reyes", "Marcus", "Tan",
                  "Lisa", "Moh", "James", "Wu", "Priya", "Lim", "Sarah", "Koh", "Calendar",
                  "Singapore", "Journey", "Area", "Coach", "Mon", "Tue", "Wed", "Thu", "Fri",
                  "Sat", "Sun", "Saturdays", "Messages", "Mail", "I", "I've", "Chloe", "Chloe's", "Alex", "Wong",
                  "Ravi", "Nair", "Chen", "Dec", "Jan", "Lisa's", "Priya's", "James's",
                  # Singapore places in schedule rows
                  "Farrer", "Park", "Tennis", "Centre", "Kallang", "East", "Coast", "Novena",
                  "Bukit", "Timah", "Tiong", "Bahru"}
        for path in artboards():
            for n in parse_html(path.read_text(encoding="utf-8")).descendants():
                if n.tag in ("h1", "h2", "h3", "button", "a", "title"):
                    # each text run (a label, a title, a line of detail) is checked on its own
                    runs = [t for d in [n, *n.descendants()] for t in d.text]
                    for run in runs:
                        words = run.split()
                        for prev, w in zip(words, words[1:]):
                            if prev == "·" or prev.endswith((".", "·", "?")):
                                continue  # a new phrase starts
                            core = w.strip(".,:;()·?")
                            if core[:1].isupper() and core not in proper and not core.isupper():
                                self.fail(f"{path.name}: not sentence case: {run!r}")

    def test_sign_in(self):
        text = visible("SignIn.dc.html")
        self.assertIn("Continue with Google", text)
        self.assertIn("Continue with Apple", text)
        self.assertIn("Sign in with email", text)
        self.assertLess(text.index("Google"), text.index("Sign in with email"))
        # Marcus's lessons are one-off everywhere else, so no series mark here
        self.assertFalse([n for n in nodes("SignIn.dc.html") if "hc-series" in n.classes()])

    def test_setup_path(self):
        text = visible("Setup-path.dc.html")
        self.assertIn("2 of 6 done", text)
        steps = ["Account", "Sport", "Photo and showcase video", "Rate and packages",
                 "Weekly hours", "Invite your students"]
        positions = [text.index(s) for s in steps]
        self.assertEqual(positions, sorted(positions), "the six steps in order")
        self.assertIn("Packages are optional", text)
        self.assertEqual(text.count("Done"), 2)
        self.assertRegex(text, r"(?i)skip")
        root = parse_html(board_text("Setup-path.dc.html"))
        items = [n for n in root.descendants() if "hc-steps__item" in n.classes()]
        self.assertEqual(len(items), 6)
        self.assertEqual(sum("is-done" in n.classes() for n in items), 2)
        bar = [n for n in root.descendants() if "hc-steps__bar" in n.classes()][0]
        self.assertEqual(len(bar.children), 6)
        self.assertEqual(bar.attrs.get("aria-valuenow"), "2")

    def test_setup_hours(self):
        text = visible("Setup-hours.dc.html")
        self.assertIn("Weekly hours", text)
        for day in ("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"):
            self.assertRegex(text, rf"\b{day}\b")
        self.assertRegex(text, r"\d{1,2}:\d{2} am – \d{1,2}:\d{2} (am|pm)")
        self.assertRegex(text, r"(?i)skip")

    def test_invite_choose(self):
        text = visible("Invite-choose.dc.html")
        for choice in ("Your booking page", "A lesson", "A package"):
            self.assertIn(choice, text)
        self.assertLess(text.index("Your booking page"), text.index("A lesson"))
        self.assertLess(text.index("A lesson"), text.index("A package"))

    def test_invite_students(self):
        text = visible("Invite-students.dc.html")
        self.assertIn("Add from contacts", text)
        html = board_text("Invite-students.dc.html")
        self.assertRegex(html, r'<label class="hc-field__label" for="[^"]+">Name</label>')
        self.assertRegex(html, r'<label class="hc-field__label" for="[^"]+">Mobile</label>')
        rows = [n for n in nodes("Invite-students.dc.html") if "hc-row" in n.classes()]
        self.assertGreaterEqual(len(rows), 4)
        for row in rows:
            name = [d.all_text() for d in row.descendants() if "hc-row__title" in d.classes()][0]
            sends = [d for d in row.descendants() if "hc-btn--pill" in d.classes()]
            self.assertEqual(len(sends), 1, "one tap per student")
            self.assertEqual(sends[0].all_text(), "Send on WhatsApp", "the tap opens WhatsApp itself")
            self.assertEqual(sends[0].attrs.get("aria-label"), f"Send to {name} on WhatsApp")
        for img in [n for n in nodes("Invite-students.dc.html") if n.tag == "img"]:
            self.assertTrue(img.attrs["src"].startswith("img/people/"))
        self.assert_no_share_sheet("Invite-students.dc.html")

    def assert_no_share_sheet(self, name):
        # 1.8: one tap per student opens that student's WhatsApp chat with the message ready;
        # no general share sheet, and WhatsApp's own screens are not drawn
        root = parse_html(board_text(name))
        self.assertFalse([n for n in root.descendants() if "hc-sheet-scrim" in n.classes()
                          or n.attrs.get("role") == "dialog"], f"{name}: no share sheet")
        self.assertFalse([n for n in root.descendants() if n.attrs.get("data-role") == "share-target"], name)
        self.assertNotRegex(board_text(name), r"(?i)whatsapp[^\"]*\.(svg|png|webp)")

    def test_invite_share(self):
        # the HiCoach screen after the first send: Marcus sent, the others one tap each
        name = "Invite-share.dc.html"
        text = visible(name)
        found = READY_MESSAGE.findall(text)
        self.assertEqual(len(found), 1, "the ready message, word for word, shown once")
        self.assertEqual(found[0][0], "Marcus")
        self.assertEqual(found[0][1], "hicoach.app/daniel-reyes")
        self.assert_no_share_sheet(name)
        rows = [n for n in nodes(name) if "hc-row" in n.classes()]
        self.assertGreaterEqual(len(rows), 4)
        first, rest = rows[0], rows[1:]
        self.assertIn("Marcus Tan", first.all_text())
        sent = [d for d in first.descendants() if d.attrs.get("data-role") == "sent"]
        self.assertEqual(len(sent), 1)
        self.assertEqual(sent[0].all_text(), "Sent on WhatsApp", "sent, in words")
        self.assertTrue(any(d.tag == "svg" for d in sent[0].descendants()), "and an icon")
        self.assertFalse([d for d in first.descendants() if d.tag in ("a", "button")], "sent: nothing to tap")
        for row in rest:
            who = [d.all_text() for d in row.descendants() if "hc-row__title" in d.classes()][0]
            sends = [d for d in row.descendants() if "hc-btn--pill" in d.classes()]
            self.assertEqual([s.all_text() for s in sends], ["Send on WhatsApp"], who)
            self.assertEqual(sends[0].attrs.get("aria-label"), f"Send to {who} on WhatsApp")

    def test_home_order(self):
        text = visible("Home.dc.html")
        for section in ("Today", "Money coming in", "On your way"):
            self.assertIn(section, text)
        self.assertLess(text.index("Today"), text.index("Money coming in"))
        self.assertLess(text.index("Money coming in"), text.index("On your way"))

    def test_home_shows_the_day_and_the_money(self):
        text = visible("Home.dc.html")
        self.assertIn("Chloe (Lisa Moh)", text, "a child shows with the parent")
        self.assertIn("Unit #12-04, tell the guard it's the tennis coach", text, "the private note")
        root = parse_html(board_text("Home.dc.html"))
        cards = [n for n in root.descendants() if "hc-lesson-card" in n.classes()]
        self.assertGreaterEqual(len(cards), 2)
        for card in cards:
            parts = {c for d in card.descendants() for c in d.classes()}
            for part in ("hc-lesson-card__start", "hc-lesson-card__who", "hc-lesson-card__place", "hc-chip"):
                self.assertIn(part, parts)
        self.assertTrue(any("hc-series" in d.classes() for c in cards for d in c.descendants()),
                        "a series lesson shows the series mark")
        self.assertRegex(text, r"(?i)wallet")
        # payouts are not automatic: the coach withdraws; a withdrawal by Saturday 23:59 is paid that Sunday
        self.assertNotIn("Next payout", text)
        self.assertIn("Withdraw by 11:59 pm tonight to be paid Sun 13 Dec", text)
        withdraw = [n for n in root.descendants() if n.tag in ("a", "button") and n.all_text() == "Withdraw"]
        self.assertEqual(len(withdraw), 1)
        self.assertNotIn("hc-btn--primary", withdraw[0].classes(), "one primary per screen; Withdraw is not it")
        # this week's figure is the backend's, for the lessons Schedule-week shows for Mon 7 - Sun 13 Dec
        week = [n for n in parse_html(board_text("Schedule-week.dc.html")).descendants()
                if n.tag == "section" and n.attrs.get("aria-labelledby") == "w1"][0]
        lessons = [r for r in week.descendants() if r.attrs.get("data-role") == "lesson"]
        this_week = [n for n in root.descendants() if n.attrs.get("data-role") == "this-week"]
        self.assertEqual(len(this_week), 1)
        # plus James Wong's late-cancelled lesson, still charged (Late-cancel-waive): Daniel keeps that money
        # (Joshua, 5 Dec 2026: a late-cancelled lesson that is still charged counts in "This week")
        charged_late_cancels = 1
        self.assertIn("James Wong", visible("Late-cancel-waive.dc.html"))
        self.assertEqual(this_week[0].all_text(), f"S${80 * (len(lessons) + charged_late_cancels):,}")
        money = [n for n in root.descendants() if n.attrs.get("aria-labelledby") == "money-title"][0].all_text()
        self.assertNotRegex(money, r"\d+ lessons?|×", "no count or sum beside the backend's figure")
        self.assertRegex(text, r"(?i)best month")
        self.assertIn("Invite", text)

    def test_new_coach_never_sees_zero_money(self):
        text = visible("Home-new-coach.dc.html")
        self.assertNotIn("S$0", text)
        self.assertIn("Invite", text)

    def test_new_coach_starts_somewhere(self):
        text = visible("Home-new-coach.dc.html")
        self.assertIn("2 of 6 done", text)
        self.assertIn("Set your hours so students can book", text)
        self.assertNotRegex(text, r"\b0 (of|lessons?|students?)\b", "no zeros")
        self.assertNotRegex(text, r"(?i)pays S\$", "no promised income")
        for m in ("First lesson", "First 5 students", "First package sold"):
            self.assertIn(m, text)
        self.assertRegex(text, r"(?i)paid upfront")
        root = parse_html(board_text("Home-new-coach.dc.html"))
        rows = [n for n in root.descendants() if "hc-milestone" in n.classes()]
        self.assertEqual(len(rows), 3)
        self.assertFalse([r for r in rows if "is-done" in r.classes()], "none done on day one")
        empties = [n for n in root.descendants() if "hc-empty" in n.classes()]
        self.assertGreaterEqual(len(empties), 2, "empty sections show their next step")
        self.assertFalse([n for n in root.descendants() if "hc-lesson-card" in n.classes()])

    def test_home_tab_bar(self):
        for name in HOME:
            root = parse_html(board_text(name))
            bars = [n for n in root.descendants() if "hc-tabbar" in n.classes()]
            self.assertEqual(len(bars), 1, name)
            items = [n for n in bars[0].descendants() if "hc-tabbar__item" in n.classes()]
            self.assertEqual([i.all_text().split()[0] for i in items], COACH_TABS, name)
            current = [i for i in items if i.attrs.get("aria-current") == "page"]
            self.assertEqual([i.all_text() for i in current], ["Home"], name)

    def test_note_on_card(self):
        root = parse_html(board_text("Schedule-day.dc.html"))
        cards = [n for n in root.descendants() if "hc-lesson-card" in n.classes()]
        self.assertTrue(cards, "the day shows lesson cards")
        notes = [d for c in cards for d in c.descendants() if "hc-lesson-card__note" in d.classes()]
        self.assertTrue(notes, "a lesson card shows the private note's first line")
        for note in notes:
            self.assertRegex(note.all_text(), r"\w{3,}")
            self.assertIn("Private note", note.all_text(), "screen readers hear what the line is")

    def test_schedule_day_shows_today_as_home_does(self):
        def cards(name):
            root = parse_html(board_text(name))
            out = []
            for c in (n for n in root.descendants() if "hc-lesson-card" in n.classes()):
                part = {k: " ".join(d.all_text() for d in c.descendants() if k in d.classes())
                        for k in ("hc-lesson-card__start", "hc-lesson-card__who", "hc-lesson-card__place",
                                  "hc-lesson-card__note", "hc-chip", "hc-series")}
                out.append(part)
            return out
        self.assertEqual(cards("Schedule-day.dc.html")[:2], cards("Home.dc.html"),
                         "today's two lessons look the same on Home and the day view")

    def test_series_choice_wording(self):
        root = parse_html(board_text("Series-edit-sheet.dc.html"))
        dialog = [n for n in root.descendants() if n.attrs.get("role") == "dialog"]
        self.assertEqual(len(dialog), 1)
        buttons = [n.all_text() for n in dialog[0].descendants() if n.tag in ("button", "a")]
        self.assertIn("This lesson only", buttons)
        self.assertIn("This and all future lessons", buttons)
        self.assertTrue([n for n in root.descendants() if "hc-sheet-scrim" in n.classes()])

    def test_requests_agree_everywhere(self):
        root = parse_html(board_text("Requests.dc.html"))
        items = [n for n in root.descendants() if n.attrs.get("data-role") == "request"]
        # a stack shows one card; each other student in it is a name, and still a request
        behind = [n for n in root.descendants() if n.attrs.get("data-role") == "stack-name"
                  and n.attrs.get("aria-pressed") == "false"]
        self.assertEqual(len(items) + len(behind), WAITING_REQUESTS)
        for path in artboards():
            shown = re.findall(r"Requests (\d+)|(\d+) requests waiting", visible_html_text(path.read_text("utf-8")))
            for count in shown:
                self.assertIn(str(WAITING_REQUESTS), count, f"{path.name}: the count of waiting requests")
        for name in SCHEDULE_TABS:
            r = parse_html(board_text(name))
            tabs = [n for n in r.descendants() if n.attrs.get("role") == "tab"]
            self.assertEqual([t.all_text().split()[0] for t in tabs if t.all_text().split()[0] in
                              ("Requests", "Upcoming", "Completed", "Cancelled")],
                             ["Requests", "Upcoming", "Completed", "Cancelled"], name)
            req = [t for t in tabs if t.all_text().startswith("Requests")][0]
            counts = [d.all_text() for d in req.descendants() if "hc-seg__count" in d.classes()]
            self.assertEqual(counts, [str(WAITING_REQUESTS)], name)
            for d in ("Day", "Week"):
                self.assertTrue([t for t in tabs if t.all_text() == d], f"{name}: {d} switch")
        for name in SCHEDULE_TABS + ["Home.dc.html"]:
            bar = [n for n in parse_html(board_text(name)).descendants() if "hc-tabbar" in n.classes()][0]
            items = [n for n in bar.descendants() if "hc-tabbar__item" in n.classes()]
            self.assertEqual([i.all_text().split()[0] for i in items], COACH_TABS, name)
            sched = items[1]
            badge = [d.all_text() for d in sched.descendants() if "hc-tabbar__badge" in d.classes()]
            self.assertEqual(badge, [str(WAITING_REQUESTS)], f"{name}: the Schedule tab badge")
            self.assertIn(f"{WAITING_REQUESTS} requests waiting", sched.all_text(), name)
            if name in SCHEDULE_TABS:
                current = [i.all_text().split()[0] for i in items if i.attrs.get("aria-current") == "page"]
                self.assertEqual(current, ["Schedule"], name)

    def test_requests(self):
        text = visible("Requests.dc.html")
        for who in ("James Wu", "Sarah Koh", "Alex Tan"):
            self.assertIn(who, text)
        root = parse_html(board_text("Requests.dc.html"))
        items = [n for n in root.descendants() if n.attrs.get("data-role") == "request"]
        for item in items:
            buttons = [b.all_text() for b in item.descendants() if b.tag == "button"]
            self.assertTrue(any(b.startswith("Accept") for b in buttons), item.all_text()[:40])
            self.assertIn("Decline", buttons)
        series = [i for i in items if "Sarah Koh" in i.all_text()][0]
        self.assertTrue([d for d in series.descendants() if "hc-series" in d.classes()])
        accept = [b.all_text() for b in series.descendants() if b.tag == "button" and b.all_text().startswith("Accept")]
        self.assertRegex(accept[0], r"(?i)every wed|series", "one acceptance for the whole series")
        move = [i for i in items if "Alex Tan" in i.all_text()][0].all_text()
        self.assertIn("Sun 13 Dec, 10:00 am", move, "the booked time")
        self.assertIn("Sun 13 Dec, 7:00 am", move, "the new time, inside Sunday's 7 to 11 am")
        self.assertNotIn("4:00 pm", move)
        self.assertGreaterEqual(text.count("note"), 2, "the student's note where there is one")
        self.assertIn("Tue 15 Dec, 6:00 pm", [i for i in items if "James Wu" in i.all_text()][0].all_text())

    def test_requests_for_one_time_are_a_stack(self):
        # Requests from different students for one time are one stack of cards (Joshua, 11 Dec 2026,
        # docs/requirements.md "How the coach compares same-time requests"). The words are the built
        # app's (same_time_stack.dart) and the sample lines are the API example's.
        def role(node, name):
            return [d for d in node.descendants() if d.attrs.get("data-role") == name]

        for board, who, history, compare in (
                ("Requests.dc.html", "James Wu", "New student", "Earns the same as Priya"),
                ("Requests-priya.dc.html", "Priya Lim", "4 lessons with you since Dec 2026",
                 "Earns the same as James")):
            with self.subTest(board):
                root = parse_html(board_text(board))
                stacks = role(root, "same-time-stack")
                self.assertEqual(len(stacks), 1)
                stack = stacks[0]
                self.assertEqual(root_requests(root)[0].attrs["aria-label"], f"Booking request from {who}",
                                 "the stack sits where its oldest request would: first")
                names = role(stack, "stack-name")
                self.assertEqual([n.all_text() for n in names], ["James", "Priya"], "first names, oldest first")
                self.assertEqual([n.attrs["aria-label"] for n in names], ["Show James Wu", "Show Priya Lim"])
                picked = [n.attrs["aria-label"] == f"Show {who}" for n in names]
                self.assertEqual([n.attrs["aria-pressed"] == "true" for n in names], picked)
                self.assertEqual(["labelStrong" in n.classes() for n in names], picked,
                                 "the picked name is heavier, not only green")
                text = stack.all_text()
                self.assertIn(f"{len(names)} students asked for this time", text)
                self.assertIn("Swipe or pick a name to see each one. Accepting one declines the others.", text)
                self.assertEqual([n.all_text() for n in role(stack, "stack-place")],
                                 [f"{picked.index(True) + 1} of {len(names)}"])
                # one whole card in front, the others only an edge behind it that screen readers skip
                cards = role(stack, "request")
                self.assertEqual([c.attrs["aria-label"] for c in cards], [f"Booking request from {who}"])
                edges = role(stack, "stack-behind")
                self.assertEqual(len(edges), len(names) - 1)
                for edge in edges:
                    self.assertEqual((edge.attrs.get("aria-hidden"), edge.all_text()), ("true", ""))
                self.assertEqual([n.all_text() for n in role(cards[0], "history")], [history])
                self.assertEqual([n.all_text() for n in role(cards[0], "compare")], [compare])
                self.assertNotIn("also asked for this time", visible(board), "the stack says it")
                for other in root_requests(root)[1:]:
                    self.assertFalse(role(other, "history") + role(other, "compare"),
                                     "only a card in a stack compares")
                # every card says what the coach earns: S$80 less the 3.6% + S$1 fee
                self.assertEqual([[n.all_text() for n in role(r, "earns")] for r in root_requests(root)],
                                 [["You earn S$76.12"], ["You earn S$76.12 per lesson paid by card"],
                                  ["You earn S$76.12"]])

    def test_accepting_one_of_a_stack_asks_first(self):
        # docs/requirements.md, "How the coach compares same-time requests"
        root = parse_html(board_text("Requests-accept-sheet.dc.html"))
        dialogs = [n for n in root.descendants() if n.attrs.get("role") == "dialog"]
        self.assertEqual(len(dialogs), 1)
        inside = list(dialogs[0].descendants())
        self.assertEqual([n.all_text() for n in inside if n.tag == "h2"], ["Accept James Wu?"])
        self.assertEqual([n.all_text() for n in inside if n.attrs.get("data-role") == "what-happens"],
                         ["Priya Lim also asked for this time. You don't need to do anything else: HiCoach "
                          "declines Priya's request, tells Priya the time is taken and suggests your other "
                          "open times."])
        boxes = [n for n in inside if n.attrs.get("type") == "checkbox"]
        self.assertEqual(len(boxes), 1)
        self.assertNotIn("checked", boxes[0].attrs, "HiCoach asks until the coach says not to")
        self.assertEqual((boxes[0].parent.tag, boxes[0].parent.all_text()), ("label", "Don't ask me again"))
        self.assertEqual([n.all_text() for n in inside if n.tag == "button"], ["Accept James", "Cancel"])

    def test_schedule_week(self):
        text = visible("Schedule-week.dc.html")
        for d in ("Mon 7", "Sun 3 Jan"):
            self.assertIn(d, text, "four weeks, Mon 7 Dec to Sun 3 Jan")
        self.assertIn("Holiday", text)
        self.assertIn("Thu 24 – Sun 27 Dec", text)
        self.assertIn("Busy · Google Calendar", text)
        busy = [n for n in nodes("Schedule-week.dc.html") if n.attrs.get("data-role") == "busy"]
        self.assertEqual(len(busy), 1)
        busy = busy[0].all_text()
        self.assertTrue(busy.startswith("Tue 15 7:00 pm"), busy)
        self.assertIn("Until 9:00 pm", busy)
        hours = weekly_hours()
        self.assertTrue(inside_hours(hours, "Tue", "7:00 pm", 120), "the busy block sits inside Tuesday's hours")
        # James Wu's request is Tue 15 Dec, 6:00 pm for 1 hour: it ends as the busy block starts
        self.assertIn("Tue 15 Dec, 6:00 pm · 1 hr", visible("Requests.dc.html"))
        self.assertLessEqual(minutes("6:00 pm") + 60, minutes("7:00 pm"))
        root = parse_html(board_text("Schedule-week.dc.html"))
        marks = [n.all_text() for n in root.descendants() if "hc-series" in n.classes()]
        self.assertEqual(marks.count("Every Sat"), 3, "Chloe on 12 Dec, 19 Dec and 2 Jan; 26 Dec is the holiday")
        rows = [n for n in root.descendants() if n.attrs.get("data-role") == "lesson"]
        self.assertFalse([r for r in rows if re.search(r"\b(24|25|26|27) Dec\b", r.attrs.get("data-date", ""))],
                         "no active lesson inside the holiday")

    def test_lesson_details(self):
        text = visible("Lesson-details.dc.html")
        for part in ("Chloe's backhand", "Your private note", "Note for Lisa", "Lisa's note",
                     "Unit #12-04, tell the guard it's the tennis coach", "Lisa books the court",
                     "1 credit reserved from Lisa's package", "Every Sat"):
            self.assertIn(part, text)
        root = parse_html(board_text("Lesson-details.dc.html"))
        buttons = [b.all_text() for b in root.descendants() if b.tag in ("button", "a")]
        for action in ("Reschedule", "Cancel", "Message", "Report rain"):
            self.assertIn(action, buttons)

    def test_cancel_reason_sheet(self):
        root = parse_html(board_text("Cancel-reason-sheet.dc.html"))
        dialog = [n for n in root.descendants() if n.attrs.get("role") == "dialog"][0]
        radios = [n for n in dialog.descendants() if n.attrs.get("role") == "radio"]
        self.assertEqual([r.all_text() for r in radios], ["Weather", "The student asked", "Other"])
        self.assertEqual([r.all_text() for r in radios if r.attrs.get("aria-checked") == "true"], ["Other"])
        text = dialog.all_text()
        for outcome in ("isn't charged", "released", "1 penalty point", "Google Calendar"):
            self.assertIn(outcome, text)
        buttons = [b for b in dialog.descendants() if b.tag == "button" and b.attrs.get("role") != "radio"]
        confirm = [b.all_text() for b in buttons if b.all_text() == "Cancel lesson"]
        self.assertEqual(len(confirm), 1)
        self.assertLess(text.index("1 penalty point"), text.index("Cancel lesson"), "outcome before confirming")

    def test_late_cancel_waive(self):
        text = visible("Late-cancel-waive.dc.html")
        self.assertIn("Cancelled late", text)
        self.assertIn("James cancelled at 8:30 am today", text)
        chips = [n for n in nodes("Late-cancel-waive.dc.html") if "hc-chip" in n.classes()]
        self.assertEqual([(c.classes(), c.all_text()) for c in chips],
                         [(["hc-chip", "hc-chip--cancelled-late"], "Cancelled late")])
        self.assertIn("S$80 charged", text)
        self.assertIn("1 credit hour", text)
        self.assertRegex(text, r"(?i)earnings for this lesson don't change")
        root = parse_html(board_text("Late-cancel-waive.dc.html"))
        buttons = [b for b in root.descendants() if b.tag == "button" and b.all_text() == "Waive late cancellation"]
        self.assertEqual(len(buttons), 1)
        self.assertIn("hc-btn--primary", buttons[0].classes())
        self.assertLess(text.index("1 credit hour"), text.index("Waive late cancellation"),
                        "the result shows before confirming")

    def test_reschedule_pick(self):
        # journey 3: Chloe's Every Sat lesson (Sat 12 Dec, 11:00 am), this lesson only, to Sun 13 Dec
        root = parse_html(board_text("Reschedule-pick.dc.html"))
        days = [n for n in root.descendants() if n.attrs.get("data-role") == "day"]
        self.assertEqual([d.attrs.get("aria-label") for d in days if d.attrs.get("aria-pressed") == "true"],
                         ["Sun 13 Dec"], "the chosen day")
        slots = [n for n in root.descendants() if n.attrs.get("data-role") == "slot"]
        self.assertEqual([re.match(r"\d{1,2}:\d{2} [ap]m", s.all_text()).group(0) for s in slots],
                         ["7:00 am", "8:00 am", "9:00 am", "10:00 am"], "Sunday's hours, 7 to 11 am")
        chosen = [s for s in slots if s.attrs.get("aria-pressed") == "true"]
        self.assertEqual([s.all_text() for s in chosen], ["9:00 am Chosen"],
                         "one slot selected, and it says so in a word, not by colour alone")
        blocked = [s for s in slots if s.attrs.get("aria-disabled") == "true"]
        for s in blocked:
            words = s.all_text().split(" ", 2)
            self.assertEqual(len(words), 3, f"a blocked time says why in words: {s.all_text()!r}")
        self.assertEqual([s.all_text() for s in blocked], ["8:00 am Priya Lim", "10:00 am Alex Tan"],
                         "Priya's and Alex's Sunday lessons")
        primaries = [n for n in root.descendants() if "hc-btn--primary" in n.classes()]
        self.assertEqual(len(primaries), 1)
        self.assertEqual(primaries[0].all_text(), "Send Sun 13 Dec, 9:00 am to Lisa")
        # Friday is Daniel's day off: it says so and can't be picked
        fri = [d for d in days if d.attrs.get("aria-label", "").startswith("Fri")]
        self.assertEqual(len(fri), 1)
        self.assertEqual(fri[0].attrs.get("aria-disabled"), "true")
        self.assertNotEqual(fri[0].attrs.get("aria-pressed"), "true")
        self.assertIn("Day off", fri[0].all_text())
        self.assertIn("day off", fri[0].attrs.get("aria-label"))
        others = [d for d in days if d is not fri[0]]
        self.assertFalse([d for d in others if d.attrs.get("aria-disabled") == "true"], "only Friday is off")
        text = visible("Reschedule-pick.dc.html")
        self.assertIn("Chloe (Lisa Moh)", text)
        self.assertIn("Sat 12 Dec, 11:00 am", text, "the booked time, which stands until Lisa answers")
        self.assertIn("This lesson only", text)
        self.assertRegex(text, r"series stays on Saturdays")

    def test_reschedule_sent_keeps_the_original_time(self):
        text = visible("Reschedule-sent.dc.html")
        self.assertIn("Reschedule requested", text)
        self.assertIn("Sun 13 Dec, 9:00 am", text, "the proposed time")
        root = parse_html(board_text("Reschedule-sent.dc.html"))
        when = [n for n in root.descendants() if n.attrs.get("data-role") == "when"]
        self.assertEqual(len(when), 1)
        self.assertIn("Sat 12 Dec, 11:00 am", when[0].all_text(), "the lesson is still at its booked time")
        self.assertIn("Sat 12 Dec, 11:00 am stands until Lisa answers", text)
        self.assertIn("This lesson only", text)
        self.assertIn("1 credit reserved from Lisa's package", text)
        self.assertRegex(text, r"reserved credit moves with it")
        self.assertFalse([n for n in root.descendants() if n.attrs.get("role") == "dialog"],
                         "the series question was asked before; no sheet here")

    def test_reschedule_accepted(self):
        text = visible("Reschedule-accepted.dc.html")
        self.assertIn("Lisa accepted", text)
        self.assertIn("Chloe (Lisa Moh)", text)
        when = [n.all_text() for n in nodes("Reschedule-accepted.dc.html") if n.attrs.get("data-role") == "when"]
        self.assertEqual(len(when), 1)
        self.assertIn("Sun 13 Dec, 9:00 am", when[0], "the lesson's new time")
        self.assertIn("Moved from Sat 12 Dec, 11:00 am", when[0])
        self.assertIn("Confirmed", text)
        self.assertNotIn("Reschedule requested", text)
        self.assertIn("This lesson only", text)
        self.assertIn("both Google Calendars", text)
        self.assertIn("Sat 19 Dec, 11:00 am", text, "the series carries on")
        self.assertIn("1 credit reserved from Lisa's package", text)
        self.assertRegex(text, r"(?i)moved with the lesson")
        self.assertLessEqual(len([n for n in nodes("Reschedule-accepted.dc.html")
                                  if "hc-btn--primary" in n.classes()]), 1)

    def test_new_lesson(self):
        root = parse_html(board_text("New-lesson.dc.html"))
        tabs = [n for n in root.descendants() if n.attrs.get("role") == "tab"]
        self.assertEqual([t.all_text() for t in tabs[:2]], ["Lesson", "Package"])
        self.assertEqual(tabs[0].attrs.get("aria-selected"), "true")
        text = visible("New-lesson.dc.html")
        for part in ("Lisa Moh", "New student", "For a child", "Chloe", "Wed 16 Dec", "8:00 am",
                     "Repeats", "Condo court, East Coast", "Leave it to the student", "Who books the court",
                     "Title", "Note for Lisa", "Your private note", "S$80", "No travel fee"):
            self.assertIn(part, text)
        html = board_text("New-lesson.dc.html")
        self.assertRegex(html, r'<label class="hc-field__label" for="[^"]+">Search your students</label>')
        switches = {n.all_text().split(" ")[0]: n.attrs.get("aria-checked")
                    for n in root.descendants() if n.attrs.get("role") == "switch"}
        self.assertEqual(switches.get("Repeats"), "false", "Repeats is off and visible")
        self.assertEqual(switches.get("For"), "true", "for a child is on")
        primaries = [n for n in root.descendants() if "hc-btn--primary" in n.classes()]
        self.assertEqual(len(primaries), 1)
        self.assertLess(text.index("S$80"), text.index(primaries[0].all_text()), "price shown before sending")

    def test_link_share(self):
        text = visible("Link-share.dc.html")
        root = parse_html(board_text("Link-share.dc.html"))
        dialog = [n for n in root.descendants() if n.attrs.get("role") == "dialog"]
        self.assertEqual(len(dialog), 1)
        targets = [n for n in dialog[0].descendants() if n.attrs.get("data-role") == "share-target"]
        self.assertGreaterEqual(len(targets), 3)
        self.assertEqual(targets[0].all_text(), "WhatsApp", "WhatsApp first")
        msg = [n for n in dialog[0].descendants() if n.attrs.get("data-role") == "message"][0].all_text()
        self.assertTrue(msg.startswith("Hi Lisa,"), msg)
        self.assertIn("lesson", msg)
        self.assertIn("Wed 16 Dec", msg)
        # a lesson link is private: /l/ plus a random 10-character Crockford base-32 code, nothing
        # personal in the address (requirements.md, "Link addresses")
        code = r"hicoach\.app/l/[0-9A-HJKMNP-TV-Z]{5}-[0-9A-HJKMNP-TV-Z]{5}"
        self.assertRegex(msg, code)
        for link in re.findall(r"hicoach\.app/\S+", text):
            self.assertRegex(link, "^" + code, "every lesson link on the share sheet uses the private format")
        self.assert_price_wording("Link-share.dc.html")
        self.assertNotRegex(msg, r"(?i)nothing is taken|not charged until|charged when", "the message promises no timing")

    def assert_price_wording(self, name):
        # the screen promises nothing about when money moves
        text = visible(name)
        self.assertNotIn("Nothing is taken", text, name)
        self.assertIn("Lisa sees the price before she confirms.", text, name)

    def test_link_waiting_names_who(self):
        text = visible("Link-waiting.dc.html")
        self.assertIn("Waiting for Lisa Moh to confirm", text)
        self.assertIn("Waiting for confirmation", text, "the status chip")
        self.assertNotRegex(text, r"Waiting for\s+to confirm")
        self.assert_price_wording("Link-waiting.dc.html")

    def test_waiting_cards_have_short_names(self):
        for name, role in (("Link-waiting.dc.html", None), ("Reschedule-sent.dc.html", "proposal")):
            links = [n for n in nodes(name) if n.tag == "a" and n.attrs.get("href", "").endswith(".dc.html")
                     and (role is None or n.attrs.get("data-role") == role) and "hc-btn" not in n.classes()]
            self.assertEqual(len(links), 1, name)
            label = links[0].attrs.get("aria-label", "")
            self.assertTrue(label, f"{name}: the waiting card has a short accessible name")
            self.assertLessEqual(len(label), 60, f"{name}: {label!r}")
            self.assertLess(len(label), len(links[0].all_text()), name)

    def test_new_student_never_blank(self):
        text = visible("Link-waiting-new-student.dc.html")
        self.assertIn("New student", text)
        self.assertIn("Waiting for confirmation", text)
        self.assertNotRegex(text, r"Waiting for\s+to confirm", "never a blank name")
        root = parse_html(board_text("Link-waiting-new-student.dc.html"))
        cards = [n for n in root.descendants() if "hc-lesson-card" in n.classes()
                 and "New student" in n.all_text()]
        self.assertEqual(len(cards), 1)
        who = [d.all_text() for d in cards[0].descendants() if "hc-lesson-card__who" in d.classes()]
        self.assertEqual(who, ["New student"])

    def test_link_confirmed(self):
        text = visible("Link-confirmed.dc.html")
        self.assertIn("Confirmed", text)
        self.assertIn("Google Calendar", text)
        self.assertIn("1 credit reserved from Lisa's package", text)
        self.assertIn("Wed 16 Dec, 8:00 am", text)
        self.assertNotIn("Waiting", text)

    def test_lesson_times_inside_the_coachs_hours(self):
        hours = weekly_hours()
        self.assertEqual(sorted(hours), sorted(DAYS))
        self.assertEqual(hours["Fri"], [], "Friday is a day off")
        found = lesson_times()
        # every board that shows a lesson, a slot or a proposed time is checked, and finds at least one
        for name in TIMED_BOARDS:
            self.assertTrue(found.get(name), f"{name}: no lesson time found, so the check would pass vacuously")
        for name, times in found.items():
            for day, start, length in times:
                self.assertTrue(inside_hours(hours, day, start, length),
                                f"{name}: {day} {start} is outside Daniel's hours")

    def test_lesson_link_closes_at_the_end_of_the_lesson(self):
        # Joshua, 5 Dec 2026: a lesson link doesn't block its time and closes at the lesson's end time
        for name in ("Link-share.dc.html", "Link-waiting.dc.html"):
            text = visible(name)
            self.assertIn("Other students can still book this time until Lisa confirms.", text, name)
            self.assertIn("by the end of the lesson, 9:00 am on Wed 16 Dec, the link closes", text, name)
            self.assertNotIn("doesn\u2019t expire", text, name)
            self.assertNotIn("7:00 am", text, name)

    def test_lesson_times_skip_deadlines(self):
        # a deadline or the moment something happened is not a lesson time
        text = ("if Lisa hasn't confirmed by Wed 16 Dec, 7:00 am · cancelled at Sat 12 Dec, 8:30 am · "
                "If you set it now, Sun 13 Dec, 8:00 pm · Set Sun 13 Dec, 8:00 pm · Wed 16 Dec, 8:00 am")
        self.assertEqual(dated_times(text), [("Wed", "8:00 am", 60)])

    # ---- 1.9 Holidays and 1.10 Google Calendar (Task 7) ----

    @staticmethod
    def holiday_lessons(name):
        return [n for n in nodes(name) if n.attrs.get("data-role") == "holiday-lesson"]

    def test_holiday_dates(self):
        root = parse_html(board_text("Holiday-dates.dc.html"))
        dates = [n for n in root.descendants() if n.attrs.get("data-role") == "date"]
        self.assertGreaterEqual(len(dates), 28, "a month to pick from")
        chosen = [d.attrs.get("aria-label", "") for d in dates if d.attrs.get("aria-pressed") == "true"]
        self.assertEqual([c.split(",")[0] for c in chosen], ["Thu 24 Dec", "Fri 25 Dec", "Sat 26 Dec", "Sun 27 Dec"])
        self.assertIn("first day", chosen[0])
        self.assertIn("last day", chosen[-1])
        text = visible("Holiday-dates.dc.html")
        self.assertIn("Thu 24 – Sun 27 Dec", text, "the range in words")
        self.assertIn("Holiday", text, "the shaded range is labelled, not colour alone")
        count = [n.all_text() for n in root.descendants() if n.attrs.get("data-role") == "count"]
        self.assertEqual(count, ["2 lessons fall in these dates"])
        primaries = [n for n in root.descendants() if "hc-btn--primary" in n.classes()]
        self.assertEqual(len(primaries), 1)
        self.assertLess(text.index(count[0]), text.index(primaries[0].all_text()), "the count before continuing")

    def test_holiday_review_names_students_and_resume(self):
        text = visible("Holiday-review.dc.html")
        self.assertIn("will be told", text)
        self.assertIn("resume", text)
        told = [n.all_text() for n in nodes("Holiday-review.dc.html") if n.attrs.get("data-role") == "told"]
        self.assertEqual(len(told), 2)
        self.assertIn("Sarah Chen", told[0])
        self.assertIn("Thu 31 Dec", told[0])
        self.assertIn("Lisa", told[1])
        self.assertIn("Sat 2 Jan", told[1])

    def test_holiday_review(self):
        name = "Holiday-review.dc.html"
        text = visible(name)
        self.assertIn("Thu 24 – Sun 27 Dec", text)
        rows = self.holiday_lessons(name)
        self.assertEqual(len(rows), 2, "every confirmed lesson in the range")
        sarah, chloe = (r.all_text() for r in rows)
        self.assertIn("Sarah Chen", sarah)
        self.assertIn("Thu 24 Dec, 6:00 pm", sarah)
        self.assertIn("isn't charged", sarah, "card: never charged")
        self.assertIn("Chloe (Lisa Moh)", chloe)
        self.assertIn("Sat 26 Dec, 11:00 am", chloe)
        self.assertRegex(chloe, r"1 credit goes back to Lisa's package", "credits: the reserved credit returns")
        for r in rows:
            self.assertNotRegex(r.all_text(), r"(?i)within 24 hours")
        self.assertIn("No penalty: every lesson is more than 24 hours away", text)
        self.assertIn("Google Calendar", text)
        self.assertRegex(text, r"hours are blocked")
        self.assertNotIn("penalty point", text)
        self.assertFalse([n for n in nodes(name) if n.attrs.get("role") in ("radio", "checkbox", "switch")
                          or n.tag in ("input", "select")], "no per-lesson choice")
        for r in rows:
            self.assertFalse([d for d in r.descendants() if d.tag in ("button", "a")], "a lesson row offers no choice")
        self.assert_destructive_confirm(name, "Set holiday and cancel 2 lessons", "No penalty")

    def assert_destructive_confirm(self, name, label, before):
        confirm = [n for n in nodes(name) if n.attrs.get("data-role") == "confirm"]
        self.assertEqual([c.all_text() for c in confirm], [label])
        self.assertNotIn("hc-btn--primary", confirm[0].classes(), "destructive, not primary")
        self.assertIn("hc-btn--destructive", confirm[0].classes(), "the system's destructive button")
        self.assertFalse([n for n in nodes(name) if "hc-btn--primary" in n.classes()])
        text = visible(name)
        self.assertLess(text.index(before), text.index(label), "the outcome before confirming")

    def test_no_keep_this_lesson(self):
        for path in artboards():
            self.assertNotRegex(path.read_text(encoding="utf-8"), r"(?i)keep this lesson", path.name)

    def test_short_notice_variant_marks_one_lesson(self):
        name = "Holiday-review-short-notice.dc.html"
        text = visible(name)
        self.assertIn("Mon 14 – Wed 16 Dec", text)
        rows = self.holiday_lessons(name)
        self.assertEqual(len(rows), 2)
        within = [r.all_text() for r in rows if re.search(r"(?i)within 24 hours", r.all_text())]
        self.assertEqual(len(within), 1, "exactly one lesson within 24 hours")
        ravi = within[0]
        self.assertIn("Ravi Nair", ravi)
        self.assertIn("Mon 14 Dec, 7:00 pm", ravi)
        self.assertIn("Ravi gets the lesson back as 1 credit hour", ravi)
        self.assertIn("You get 1 penalty point", ravi)
        self.assertNotRegex(ravi, r"(?i)card", "no card-paid lesson inside 24 hours (open question)")
        chloe = [r.all_text() for r in rows if r.all_text() != ravi][0]
        self.assertIn("Chloe (Lisa Moh)", chloe)
        self.assertIn("Wed 16 Dec, 8:00 am", chloe)
        self.assertIn("1 credit goes back to Lisa's package", chloe)
        self.assertRegex(chloe, r"(?i)no penalty")
        self.assertEqual(text.count("penalty point"), 1)
        self.assertIn("will be told", text)
        self.assertIn("Mon 21 Dec", text, "Ravi's series resumes after the range")
        # "tomorrow" is anchored: the variant is set on Sun 13 Dec, 8:00 pm, 23 hours before Ravi's lesson
        self.assertIn("If you set it now, Sun 13 Dec, 8:00 pm", text)
        self.assertIn("Mon 14 Dec, 7:00 pm, tomorrow", ravi)
        told = [n.all_text() for n in nodes(name) if n.attrs.get("data-role") == "told"]
        self.assertIn("Chloe's lessons carry on Sat 19 Dec.", told[1], "when their lessons resume")
        self.assertFalse([n for n in nodes(name) if n.attrs.get("role") in ("radio", "checkbox", "switch")])
        self.assert_destructive_confirm(name, "Set holiday and cancel 2 lessons", "You get 1 penalty point")

    def test_holiday_done(self):
        text = visible("Holiday-done.dc.html")
        for part in ("Holiday set", "Thu 24 – Sun 27 Dec", "2 lessons cancelled",
                     "Sarah Chen and Lisa Moh have been told", "resume", "Thu 31 Dec", "Sat 2 Jan",
                     "Google Calendar"):
            self.assertIn(part, text)
        self.assertRegex(text, r"hours are blocked")
        primaries = [n for n in nodes("Holiday-done.dc.html") if "hc-btn--primary" in n.classes()]
        self.assertEqual(len(primaries), 1)
        self.assertRegex(primaries[0].all_text(), r"(?i)schedule")

    def test_calendar_connect(self):
        text = visible("Calendar-connect.dc.html")
        for does in ("Adds confirmed lessons", "Deletes cancelled lessons", "Moves rescheduled lessons",
                     "Reads your busy times"):
            self.assertIn(does, text)
        self.assertRegex(text, r"(?i)students can't book")
        primaries = [n for n in nodes("Calendar-connect.dc.html") if "hc-btn--primary" in n.classes()]
        self.assertEqual([p.all_text() for p in primaries], ["Connect Google Calendar"])
        buttons = [n.all_text() for n in nodes("Calendar-connect.dc.html") if n.tag in ("button", "a")]
        self.assertTrue([b for b in buttons if "Apple Calendar" in b], "Apple Calendar on this iPhone")
        self.assertRegex(text, r"(?i)later in settings")
        self.assertNotIn("@", text, "no invented email address")
        self.assertLess(text.index("Reads your busy times"), text.index("Connect Google Calendar"),
                        "what HiCoach does, before connecting")

    def test_main_overview(self):
        text = visible("Main.dc.html")
        for n in range(1, 11):
            self.assertRegex(text, rf"\b1\.{n}\b")
        for j in ("New coach: first invite", "Lock in a lesson on WhatsApp",
                  "Reschedule a series lesson", "Holiday"):
            self.assertIn(j, text)
        hrefs = [n.attrs.get("href") for n in nodes("Main.dc.html") if n.tag == "a"]
        self.assertIn("SignIn.dc.html", hrefs)
        parts = {li.all_text().split()[0]: li.all_text() for li in nodes("Main.dc.html") if li.tag == "li"}
        for drawn in ("1.1", "1.2", "1.3", "1.4", "1.5", "1.6", "1.7", "1.8", "1.9", "1.10"):
            self.assertIn("Drawn", parts[drawn], f"{drawn} is marked drawn")
        for first in ("SignIn.dc.html", "New-lesson.dc.html", "Lesson-details.dc.html", "Holiday-dates.dc.html"):
            self.assertIn(first, hrefs, f"Main starts a journey at {first}")


class SharedClockTests(unittest.TestCase):
    """"Now" is Sat 12 Dec 2026, about 8:45 am (design/README.md). Every board agrees with it."""

    NOW = minutes("8:45 am")  # on Sat 12 Dec

    def test_readme_states_now(self):
        readme = (ROOT / "design" / "README.md").read_text(encoding="utf-8")
        self.assertRegex(readme, r"Sat 12 Dec 2026, about 8:45 am")

    def test_today_before_and_after_now(self):
        # Marcus's 9:00 am lesson today has not happened yet, so it is still Confirmed
        for name in ("Home.dc.html", "Schedule-day.dc.html"):
            cards = [n for n in nodes(name) if "hc-lesson-card" in n.classes()]
            for card in cards:
                start = [d.all_text() for d in card.descendants() if "hc-lesson-card__start" in d.classes()][0]
                chips = [d.all_text() for d in card.descendants() if "hc-chip" in d.classes()]
                self.assertGreater(minutes(start), self.NOW, f"{name}: {start} is still to come")
                self.assertEqual(chips, ["Confirmed"], f"{name}: {start}")
        self.assertIn("Saturday 12 December", visible("Home.dc.html"))

    def test_cancelled_at_is_before_now(self):
        text = visible("Late-cancel-waive.dc.html")
        at = re.search(r"cancelled at (\d{1,2}:\d{2} [ap]m) today", text).group(1)
        lesson = re.search(r"Sat 12 Dec, (\d{1,2}:\d{2} [ap]m)", text).group(1)
        self.assertLess(minutes(at), self.NOW, "the cancellation already happened")
        self.assertLess(minutes(lesson) - minutes(at), 24 * 60, "inside the 24-hour window")

    def test_under_24_hours_is_true_now(self):
        # the cancel sheet says Priya's Sun 13 Dec, 8:00 am lesson is less than 24 hours away
        text = visible("Cancel-reason-sheet.dc.html")
        self.assertIn("Sun 13 Dec, 8:00 am", text)
        self.assertIn("less than 24 hours away", text)
        self.assertLess(24 * 60 + minutes("8:00 am") - self.NOW, 24 * 60)
        # the short-notice variant is set Sun 13 Dec, 8:00 pm; Ravi's lesson is Mon 14 Dec, 7:00 pm
        self.assertLess(24 * 60 + minutes("7:00 pm") - minutes("8:00 pm"), 24 * 60)

    def test_withdraw_deadline_is_tonight(self):
        # a withdrawal made by Saturday 23:59 is paid out that Sunday; now is Saturday morning
        self.assertIn("Withdraw by 11:59 pm tonight to be paid Sun 13 Dec", visible("Home.dc.html"))
        self.assertLess(self.NOW, minutes("11:59 pm"))


class ReadmeTests(unittest.TestCase):
    def test_readme_hand_over(self):
        readme = (ROOT / "design" / "README.md").read_text(encoding="utf-8")
        self.assertNotIn("Press Play", readme)
        self.assertIn("open Main on the canvas", readme)
        # every place on a board is in the README's places list
        places = ("Farrer Park", "Kallang", "East Coast", "Novena", "Bukit Timah", "Tiong Bahru")
        for place in places:
            self.assertIn(place, readme)
            self.assertTrue(any(place in visible(p.name) for p in artboards()), place)
        self.assertRegex(readme, r"(?s)Package tab.*area 3")
        self.assertIn("hicoach.app/daniel-reyes", readme, "open question 1 covers the booking-page link")
        self.assertRegex(readme, r"(?i)outcome sentences")
        for comp in ("LessonActionBar", "DayStrip", "SlotChip", "RadioRow", "Switch"):
            self.assertIn(comp, readme)


class DesignSystemCopyTests(unittest.TestCase):
    def test_copy_is_current(self):
        from design import build_ds_copy

        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "hicoach"
            build_ds_copy.build(out)
            built = {str(p.relative_to(out)): p.read_bytes() for p in out.rglob("*") if p.is_file()}
        committed = {str(p.relative_to(DS_COPY)): p.read_bytes() for p in DS_COPY.rglob("*") if p.is_file()}
        self.assertEqual(sorted(built), sorted(committed))
        for name, data in built.items():
            self.assertEqual(data, committed[name], f"{name} is stale: run python3 design/build_ds_copy.py")

    def test_copy_has_the_system_files(self):
        for rel in ("tokens.json", "components/bundle.css", "tokens.css"):
            self.assertTrue((DS_COPY / rel).is_file(), rel)
        self.assertEqual((DS_COPY / "tokens.json").read_bytes(), (SYSTEM / "tokens.json").read_bytes())
        self.assertEqual((DS_COPY / "components/bundle.css").read_bytes(),
                         (SYSTEM / "components/bundle.css").read_bytes())
        fonts = sorted(p.name for p in (SYSTEM / "fonts").glob("*.woff2"))
        self.assertEqual(sorted(p.name for p in (DS_COPY / "fonts").glob("*.woff2")), fonts)

    def test_tokens_css_compiled(self):
        css = (DS_COPY / "tokens.css").read_text(encoding="utf-8")
        tokens = json.loads((SYSTEM / "tokens.json").read_text(encoding="utf-8"))
        blocks = re.findall(r"([^{}]+)\{([^{}]*)\}", re.sub(r"/\*.*?\*/", "", css, flags=re.S))
        by_sel = {}
        for sel, body in blocks:
            by_sel.setdefault(" ".join(sel.split()), []).append(body)
        themed = by_sel[':root, [data-theme="light"]'][0]
        for t in tokens["color"]["tokens"]:
            self.assertIn(f"--{t['name']}: {t['value']};", themed)
        for t in tokens["shadow"]["tokens"]:
            self.assertIn(f"--{t['name']}: {t['value']};", themed)
        plain = by_sel[":root"][0]
        for fam in ("spacing", "radius"):
            for t in tokens[fam]["tokens"]:
                self.assertIn(f"--{t['name']}: {t['value']};", plain)
        for key, stack in tokens["type"]["families"].items():
            self.assertIn(f"--font-{key}: {stack};", plain)
        for g in tokens["type"]["groups"]:
            for s in g["styles"]:
                body = by_sel["." + s["name"]][0]
                self.assertIn(f"font-family: var(--font-{g['family']});", body)
                self.assertIn(f"font-size: {s['fontSize']}px;", body)
                self.assertIn(f"line-height: {s['lineHeight']}px;", body)
                self.assertIn(f"font-weight: {s['fontWeight']};", body)
                self.assertIn("letter-spacing:", body)
        faces = by_sel["@font-face"]
        self.assertEqual(len(faces), len(tokens["type"]["fonts"]))
        for f in tokens["type"]["fonts"]:
            self.assertTrue(any(f'src: url("{f["file"]}")' in b and f"font-weight: {f['weight']};" in b
                                for b in faces), f["file"])


if __name__ == "__main__":
    unittest.main()
