"""Checks the student app drawings (design/student/project).

Run from the repo root: python3 -m unittest design/test_student.py -v
"""
import datetime
import json
import re
import tempfile
import unittest
from pathlib import Path

from design import build_ds_copy
from design.test_canvas import StrictTags, inside_hours, weekly_hours
from design.test_design import COLOUR_FUNCS, HEX, parse_html, visible_html_text

ROOT = Path(__file__).resolve().parent.parent
CANVAS = ROOT / "design" / "student" / "project"
TABS = ["Home", "Lessons", "Messages", "Account"]
TAB_SCREENS = ["Home", "Home-new", "Lessons", "Lessons-history", "Messages", "Account"]
STYLESHEETS = ["ds/hicoach/tokens.css", "ds/hicoach/components/bundle.css", "student.css"]
MONTHS = {"Nov": 11, "Dec": 12, "Jan": 1}


def boards():
    return sorted(CANVAS.glob("*.dc.html"))


def read(path):
    return path.read_text(encoding="utf-8")


def nodes(path):
    return list(parse_html(read(path)).descendants())


class StudentDrawingTests(unittest.TestCase):
    def test_every_drawing_is_on_the_canvas_and_none_overlap(self):
        index = json.loads(read(CANVAS / "canvas.json"))
        on_disk = {p.name for p in boards()}
        self.assertEqual(on_disk, set(index["boards"]))
        self.assertEqual(sorted(index["order"]), sorted(on_disk))
        frames = list(index["boards"].items())
        for i, (name, a) in enumerate(frames):
            for other, b in frames[i + 1:]:
                apart = (a["x"] + a["w"] <= b["x"] or b["x"] + b["w"] <= a["x"]
                         or a["y"] + a["h"] <= b["y"] or b["y"] + b["h"] <= a["y"])
                self.assertTrue(apart, f"{name} covers {other}")

    def test_phone_size_and_stylesheets(self):
        index = json.loads(read(CANVAS / "canvas.json"))
        for path in boards():
            board = index["boards"][path.name]
            self.assertIn(f"width: 390px; height: {board['h']}px", read(path), path.name)
            if board["h"] != 844:
                self.assertIn("full content height", board["title"], path.name)
            links = [n.attrs["href"] for n in nodes(path) if n.tag == "link"]
            self.assertEqual(links, STYLESHEETS, path.name)

    def test_markup_links_and_labels(self):
        for path in boards():
            parser = StrictTags()
            parser.feed(read(path))
            parser.close()
            self.assertEqual(parser.errors + parser.stack, [], path.name)
            ids = {n.attrs["id"] for n in nodes(path) if n.attrs.get("id")}
            for n in nodes(path):
                ref = n.attrs.get("href") if n.tag in ("a", "link") else n.attrs.get("src") if n.tag == "img" else None
                if ref and not ref.startswith("#"):
                    self.assertTrue((CANVAS / ref).is_file(), f"{path.name}: {ref}")
                if n.tag in ("a", "button"):
                    self.assertTrue(n.all_text() or n.attrs.get("aria-label"), f"{path.name}: unlabelled control")
                if n.tag in ("input", "textarea"):
                    self.assertTrue(n.attrs.get("id") or n.attrs.get("aria-label"), path.name)
                if n.attrs.get("aria-labelledby"):
                    self.assertIn(n.attrs["aria-labelledby"], ids, path.name)

    def test_colours_and_text_sizes_come_from_the_system(self):
        for path in boards():
            html = read(path)
            self.assertIsNone(HEX.search(html), path.name)
            self.assertIsNone(COLOUR_FUNCS.search(html), path.name)
            self.assertNotRegex(html, r"font-size\s*:", path.name)
        css = read(CANVAS / "student.css")
        tokens = read(CANVAS / "ds/hicoach/tokens.css") + css
        self.assertEqual(sorted(HEX.findall(css)), sorted(["#fff1cc", "#b86e00", "#6e3e00"]), "only the app's ambers")
        for used in set(re.findall(r"var\((--[\w-]+)\)", css + "".join(map(read, boards())))):
            self.assertIn(f"{used}:", tokens, f"{used} is not a token")
        for size in re.findall(r"font-size:\s*(\d+)px", css):
            self.assertGreaterEqual(int(size), 12)

    def test_the_four_tabs(self):
        for name in TAB_SCREENS:
            items = [n for n in nodes(CANVAS / f"{name}.dc.html") if "hc-tabbar__item" in n.classes()]
            labels = [next(d.all_text() for d in n.descendants() if d.tag == "span") for n in items]
            self.assertEqual(labels, TABS, name)
            current = [label for n, label in zip(items, labels) if n.attrs.get("aria-current") == "page"]
            self.assertEqual(current, [name.split("-")[0]], name)

    def test_one_main_button_a_screen(self):
        for path in boards():
            primary = [n for n in nodes(path) if "hc-btn--primary" in n.classes()]
            self.assertLessEqual(len(primary), 1, path.name)

    def test_copy_rules(self):
        for path in boards():
            text = visible_html_text(read(path))
            self.assertNotRegex(text, r"[!—]", path.name)
            self.assertNotRegex(text, r"(?i)\bsessions?\b", path.name)
            self.assertNotRegex(text, r"S\$0\b|S\$\d+\.", path.name)

    def test_days_of_the_week_are_right(self):
        for path in boards():
            for weekday, day, month in re.findall(r"\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun) (\d{1,2}) (Nov|Dec|Jan)\b",
                                                  visible_html_text(read(path))):
                date = datetime.date(2027 if month == "Jan" else 2026, MONTHS[month], int(day))
                self.assertEqual(date.strftime("%a"), weekday, f"{path.name}: {date}")

    def test_lessons_are_inside_daniels_hours(self):
        hours = weekly_hours()
        for path in boards():
            text = re.sub(r"answer by \w+ \d+ \w+, \S+ [ap]m", "", visible_html_text(read(path)))
            for day, start in re.findall(r"\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun) \d{1,2} (?:Nov|Dec|Jan),? (\d{1,2}:\d{2} [ap]m)", text):
                self.assertTrue(inside_hours(hours, day, start), f"{path.name}: {day} {start}")
        slots = [n.all_text() for n in nodes(CANVAS / "Book-times.dc.html") if "hc-slot__time" in n.classes()]
        self.assertTrue(slots)
        for start in slots:
            self.assertTrue(inside_hours(hours, "Wed", start, 90), f"1 h 30 min from {start}")
            self.assertRegex(start, r":(00|30) ", "on the hour or the half hour")
        lengths = [n.all_text() for n in nodes(CANVAS / "Book-times.dc.html") if "hc-seg__item" in n.classes()]
        self.assertEqual(lengths, ["30 min", "1 h", "1 h 30 min", "2 h"], "Joshua, 11 Dec 2026")

    def test_design_system_copy_is_current(self):
        with tempfile.TemporaryDirectory() as tmp:
            fresh = build_ds_copy.build(Path(tmp) / "hicoach")
            for file in (p for p in fresh.rglob("*") if p.is_file()):
                name = file.relative_to(fresh)
                self.assertEqual(file.read_bytes(), (CANVAS / "ds" / "hicoach" / name).read_bytes(),
                                 f"{name} is stale: run python3 design/build_ds_copy.py")


if __name__ == "__main__":
    unittest.main()
