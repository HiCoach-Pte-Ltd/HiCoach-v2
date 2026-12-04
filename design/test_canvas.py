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
REQUIRED_BOARDS = ["Main.dc.html"] + JOURNEY_1 + HOME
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
# document.querySelector('body > div').getBoundingClientRect().height. Measured 5 Dec 2026: 922.
MAIN_CONTENT_HEIGHT = 922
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
                self.assertIn("width: 390px", style, path.name)
                self.assertIn("height: 844px", style, path.name)
                self.assertIn("overflow: hidden", style, path.name)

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
            for cents in re.findall(r"S\$\d[\d,]*(\.\d+)?", text):
                self.assertFalse(cents, f"{path.name}: prices are whole dollars (S$80)")
            for t in re.findall(r"\b\d{1,2}(?::\d{2})?\s?(?:am|pm|AM|PM)\b", text):
                self.assertRegex(t, r"^\d{1,2}:\d{2} (am|pm)$", f"{path.name}: time {t}")

    def test_sentence_case_headings_and_buttons(self):
        proper = {"HiCoach", "Google", "Apple", "WhatsApp", "Daniel", "Reyes", "Marcus", "Tan",
                  "Lisa", "Moh", "James", "Wu", "Priya", "Lim", "Sarah", "Koh", "Calendar",
                  "Singapore", "Journey", "Area", "Coach", "Mon", "Tue", "Wed", "Thu", "Fri",
                  "Sat", "Sun", "Messages", "Mail", "I", "I've"}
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
            sends = [d for d in row.descendants() if "hc-btn--pill" in d.classes()]
            self.assertEqual(len(sends), 1, "one tap per student")
        for img in [n for n in nodes("Invite-students.dc.html") if n.tag == "img"]:
            self.assertTrue(img.attrs["src"].startswith("img/people/"))

    def test_invite_share(self):
        text = visible("Invite-share.dc.html")
        m = READY_MESSAGE.search(text)
        self.assertIsNotNone(m, "the ready message, word for word")
        self.assertEqual(m.group(1), "Marcus")
        root = parse_html(board_text("Invite-share.dc.html"))
        self.assertTrue([n for n in root.descendants() if "hc-sheet-scrim" in n.classes()])
        targets = [n for n in root.descendants() if "share-target" in n.attrs.get("data-role", "")]
        self.assertGreaterEqual(len(targets), 3)
        self.assertEqual(targets[0].all_text(), "WhatsApp", "WhatsApp first")
        self.assertNotRegex(board_text("Invite-share.dc.html"), r"(?i)whatsapp[^\"]*\.(svg|png|webp)")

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
        self.assertRegex(text, r"Sun 13 Dec", "the next Sunday payout")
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

    def test_main_overview(self):
        text = visible("Main.dc.html")
        for n in range(1, 11):
            self.assertRegex(text, rf"\b1\.{n}\b")
        for j in ("New coach: first invite", "Lock in a lesson on WhatsApp",
                  "Reschedule a series lesson", "Holiday"):
            self.assertIn(j, text)
        hrefs = [n.attrs.get("href") for n in nodes("Main.dc.html") if n.tag == "a"]
        self.assertIn("SignIn.dc.html", hrefs)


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
