"""Checks that the design system foundations match docs/brand.md."""
import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BRAND = ROOT / "docs" / "brand.md"
PROJECT = ROOT / "design" / "system" / "project"

STYLES = {
    # name: (size, line height, weight, letterSpacing em, family key)
    "display": (34, 40, 700, -0.03, "display"),
    "title1": (26, 32, 700, -0.02, "display"),
    "title2": (20, 26, 600, -0.01, "display"),
    "price": (18, 24, 700, 0, "display"),
    "body": (16, 24, 400, 0, "body"),
    "bodyStrong": (16, 24, 600, 0, "body"),
    "label": (14, 20, 500, 0, "body"),
    "caption": (12, 16, 500, 0.01, "body"),
    "labelStrong": (14, 20, 600, 0, "body"),
}


def first_colour_table():
    text = BRAND.read_text(encoding="utf-8")
    section = text.split("## Colour tokens", 1)[1]
    rows = {}
    started = False
    for line in section.splitlines():
        if line.startswith("|"):
            started = True
            cells = [c.strip() for c in line.strip().strip("|").split("|")]
            if re.fullmatch(r"#[0-9A-Fa-f]{6}", cells[1]):
                rows[cells[0]] = cells[1]
        elif started:
            break
    return rows


def num(value):
    return float(str(value).replace("px", "").replace("em", ""))


class DesignSystemTests(unittest.TestCase):
    def tokens(self):
        return json.loads((PROJECT / "tokens.json").read_text(encoding="utf-8"))

    def test_colours_match_brand(self):
        brand = first_colour_table()
        # 21 brand colours and the 8 crown metals (Joshua, 9 Dec 2026). The count shows the whole
        # table was read; a colour added to docs/brand.md is added to tokens.json and counted here.
        self.assertEqual(len(brand), 29)
        tokens = {t["name"]: t for t in self.tokens()["color"]["tokens"]}
        for name, hexv in brand.items():
            self.assertIn(name, tokens)
            self.assertEqual(tokens[name]["value"].lower(), hexv.lower(), name)
        self.assertEqual(tokens["greyOnDark"]["value"].lower(), "#a9b6af")
        self.assertEqual(tokens["danger"]["value"].lower(), "#b5443f")
        self.assertEqual(set(tokens), set(brand) | {"greyOnDark", "danger"})
        for t in tokens.values():
            self.assertTrue(t["usage"].strip(), t["name"])
        themes = self.tokens()["color"]["themes"]
        self.assertEqual([(t["id"], t["name"]) for t in themes], [("light", "Light")])

    def test_type_scale_matches_brand(self):
        type_ = self.tokens()["type"]
        self.assertIn("Sora", type_["families"]["display"])
        self.assertIn("Plus Jakarta Sans", type_["families"]["body"])
        styles = {}
        for g in type_["groups"]:
            for s in g["styles"]:
                styles[s["name"]] = (g["family"], s)
        self.assertEqual(set(styles), set(STYLES))
        for name, (size, line, weight, tracking, fam) in STYLES.items():
            family, s = styles[name]
            self.assertEqual(family, fam, name)
            self.assertEqual(num(s["fontSize"]), size, name)
            self.assertEqual(num(s["lineHeight"]), line, name)
            self.assertEqual(int(s["fontWeight"]), weight, name)
            self.assertAlmostEqual(num(s.get("letterSpacing", 0)), tracking, places=4, msg=name)
        fonts = {(f["family"], str(f["weight"]), f["file"]) for f in type_["fonts"]}
        self.assertEqual(fonts, {
            ("Sora", "600", "fonts/Sora-SemiBold.woff2"),
            ("Sora", "700", "fonts/Sora-Bold.woff2"),
            ("Sora", "800", "fonts/Sora-ExtraBold.woff2"),
            ("Plus Jakarta Sans", "400", "fonts/PlusJakartaSans-Regular.woff2"),
            ("Plus Jakarta Sans", "500", "fonts/PlusJakartaSans-Medium.woff2"),
            ("Plus Jakarta Sans", "600", "fonts/PlusJakartaSans-SemiBold.woff2"),
        })
        for f in type_["fonts"]:
            self.assertTrue((PROJECT / f["file"]).is_file(), f["file"])

    def test_shape_spacing_shadow(self):
        t = self.tokens()
        radius = {x["name"]: num(x["value"]) for x in t["radius"]["tokens"]}
        self.assertEqual(radius, {"radius-sm": 10, "radius-md": 14, "radius-lg": 20, "radius-pill": 100})
        space = {x["name"]: num(x["value"]) for x in t["spacing"]["tokens"]}
        self.assertEqual(space, {f"space-{n}": n for n in (4, 8, 12, 16, 20, 24, 32, 40)})
        shadow = t["shadow"]["tokens"]
        self.assertEqual([(s["name"], s["value"]) for s in shadow],
                         [("shadowCard", "0 14px 30px -20px rgba(0,0,0,.25)")])

    def test_index(self):
        idx = json.loads((PROJECT / "design-system.json").read_text(encoding="utf-8"))
        self.assertEqual(idx["v"], 3)
        self.assertEqual(idx["layout"], "files")
        self.assertEqual(idx["title"], "HiCoach")
        self.assertEqual(idx["namespace"], "HiCoach")
        self.assertEqual(idx["libraries"], [])

    def test_readme_is_a_brand_book(self):
        readme = (PROJECT / "README.md").read_text(encoding="utf-8")
        headings = re.findall(r"^#{1,3} (.+)$", readme, re.M)
        for h in ("Voice and copy", "Colour", "Type", "Shape and spacing", "Icons", "Components"):
            self.assertIn(h, headings)
        self.assertRegex(readme, r"booked hour is always a .lesson.")
        self.assertNotIn("!", readme.replace("![", ""))


# ---------------------------------------------------------------------------
# Components (Task 2)
# ---------------------------------------------------------------------------

COMPONENTS_DIR = PROJECT / "components"
COMPONENTS = [
    "Button", "StatusChip", "SeriesMark", "LessonCard", "ListRow", "EmptyStateCard",
    "ProgressSteps", "SegmentedControl", "BottomSheet", "TextField", "PickerRow",
    "Avatar", "VerifiedBadge", "CoachCard", "TabBar", "MilestoneRow",
    # promoted from the area 1 screens (final review)
    "LessonActionBar", "DayStrip", "SlotChip", "RadioRow", "Switch",
]
CLASSES = {
    "Button": ["hc-btn", "hc-btn--primary", "hc-btn--secondary", "hc-btn--pill", "hc-btn--text",
               "hc-btn--sm", "hc-btn--destructive"],
    "StatusChip": ["hc-chip"], "SeriesMark": ["hc-series"],
    "LessonCard": ["hc-lesson-card", "hc-lesson-card__time", "hc-lesson-card__who",
                   "hc-lesson-card__place", "hc-lesson-card__note", "hc-lesson-card__status"],
    "ListRow": ["hc-row"], "EmptyStateCard": ["hc-empty"], "ProgressSteps": ["hc-steps"],
    "SegmentedControl": ["hc-seg"], "BottomSheet": ["hc-sheet"], "TextField": ["hc-field"],
    "PickerRow": ["hc-picker"], "Avatar": ["hc-avatar"], "VerifiedBadge": ["hc-verified"],
    "CoachCard": ["hc-coach-card"], "TabBar": ["hc-tabbar"], "MilestoneRow": ["hc-milestone"],
    "LessonActionBar": ["hc-lesson-actions", "hc-lesson-actions__item", "hc-lesson-actions__item--danger"],
    "DayStrip": ["hc-daystrip", "hc-daystrip__day", "hc-daystrip__name", "hc-daystrip__date",
                 "hc-daystrip__note"],
    "SlotChip": ["hc-slot", "hc-slot__time", "hc-slot__note"],
    "RadioRow": ["hc-radio", "hc-radio__mark"],
    "Switch": ["hc-switch", "hc-switch__icon", "hc-switch__body", "hc-switch__label", "hc-switch__sub",
               "hc-switch__track", "hc-switch__thumb"],
}
STATUSES = {
    "requested": "Requested",
    "confirmed": "Confirmed",
    "waiting-for-confirmation": "Waiting for confirmation",
    "reschedule-requested": "Reschedule requested",
    "cancelled": "Cancelled",
    "cancelled-late": "Cancelled late",
    "completed": "Completed",
}
LONG_NAME = "Alexander Tan-Wijaya (for Isabelle)"
MARKER = re.compile(r'^<!-- @dsCard (?:group="[^"]+" )?height=\d+(?: [a-z]+="[^"]*")* -->$')
# CSS named colours (CSS Color 4); "transparent" and "currentColor" are allowed keywords.
NAMED_COLOURS = set("""
aliceblue antiquewhite aqua aquamarine azure beige bisque black blanchedalmond blue blueviolet
brown burlywood cadetblue chartreuse chocolate coral cornflowerblue cornsilk crimson cyan darkblue
darkcyan darkgoldenrod darkgray darkgreen darkgrey darkkhaki darkmagenta darkolivegreen darkorange
darkorchid darkred darksalmon darkseagreen darkslateblue darkslategray darkslategrey darkturquoise
darkviolet deeppink deepskyblue dimgray dimgrey dodgerblue firebrick floralwhite forestgreen fuchsia
gainsboro ghostwhite gold goldenrod gray green greenyellow grey honeydew hotpink indianred indigo
ivory khaki lavender lavenderblush lawngreen lemonchiffon lightblue lightcoral lightcyan
lightgoldenrodyellow lightgray lightgreen lightgrey lightpink lightsalmon lightseagreen lightskyblue
lightslategray lightslategrey lightsteelblue lightyellow lime limegreen linen magenta maroon
mediumaquamarine mediumblue mediumorchid mediumpurple mediumseagreen mediumslateblue
mediumspringgreen mediumturquoise mediumvioletred midnightblue mintcream mistyrose moccasin
navajowhite navy oldlace olive olivedrab orange orangered orchid palegoldenrod palegreen
paleturquoise palevioletred papayawhip peachpuff peru pink plum powderblue purple rebeccapurple red
rosybrown royalblue saddlebrown salmon sandybrown seagreen seashell sienna silver skyblue slateblue
slategray slategrey snow springgreen steelblue tan teal thistle tomato turquoise violet wheat white
whitesmoke yellow yellowgreen
""".split())
HEX = re.compile(r"#(?:[0-9a-fA-F]{8}|[0-9a-fA-F]{6}|[0-9a-fA-F]{3,4})\b")
COLOUR_FUNCS = re.compile(r"\b(?:rgba?|hsla?|hwb|lab|lch|oklab|oklch|color)\(", re.I)
SVG_PAINT_ATTR = re.compile(r'\b(fill|stroke|stop-color|flood-color|lighting-color|color)\s*=\s*"([^"]*)"', re.I)


class Node:
    def __init__(self, tag, attrs, parent):
        self.tag, self.attrs, self.parent = tag, dict(attrs), parent
        self.children, self.text = [], []

    def classes(self):
        return (self.attrs.get("class") or "").split()

    def all_text(self):
        out = list(self.text)
        for c in self.children:
            out.append(c.all_text())
        return " ".join(t for t in out if t).strip()

    def descendants(self):
        for c in self.children:
            yield c
            yield from c.descendants()


VOID = {"area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source",
        "track", "wbr"}


def parse_html(text):
    from html.parser import HTMLParser

    root = Node("#root", [], None)

    class P(HTMLParser):
        cur = root
        skip = 0

        def handle_starttag(self, tag, attrs):
            node = Node(tag, attrs, self.cur)
            self.cur.children.append(node)
            if tag in ("style", "script"):
                self.skip += 1
            if tag not in VOID:
                self.cur = node

        def handle_startendtag(self, tag, attrs):
            self.cur.children.append(Node(tag, attrs, self.cur))

        def handle_endtag(self, tag):
            if tag in VOID:
                return
            n = self.cur
            while n is not root and n.tag != tag:
                n = n.parent
            if n is not root:
                if tag in ("style", "script"):
                    self.skip -= 1
                self.cur = n.parent

        def handle_data(self, data):
            if not self.skip and data.strip():
                self.cur.text.append(" ".join(data.split()))

    P(convert_charrefs=True).feed(text)
    return root


def visible_html_text(text):
    text = re.sub(r"<!--.*?-->", " ", text, flags=re.S)
    return parse_html(text).all_text()


def visible_markdown_text(text):
    text = re.sub(r"```.*?```", " ", text, flags=re.S)
    text = re.sub(r"`[^`]*`", " ", text)
    return text


def css_chunks(path):
    text = path.read_text(encoding="utf-8")
    if path.suffix == ".css":
        return [text]
    chunks = re.findall(r"<style[^>]*>(.*?)</style>", text, flags=re.S | re.I)
    chunks += re.findall(r'\sstyle\s*=\s*"([^"]*)"', text, flags=re.I)
    return chunks


def css_rules(css):
    css = re.sub(r"/\*.*?\*/", "", css, flags=re.S)
    return re.findall(r"([^{}]+)\{([^{}]*)\}", css)


def bundle_rules():
    return css_rules((COMPONENTS_DIR / "bundle.css").read_text(encoding="utf-8"))


def decl_list(body):
    out = []
    for d in body.split(";"):
        if ":" in d:
            k, v = d.split(":", 1)
            out.append((k.strip().lower(), v.strip()))
    return out


def decls(body):
    return dict(decl_list(body))


class ComponentTests(unittest.TestCase):
    def preview(self, comp):
        return (COMPONENTS_DIR / comp / "preview.html").read_text(encoding="utf-8")

    def all_previews(self):
        return sorted(COMPONENTS_DIR.glob("*/preview.html"))

    def test_every_component_has_readme_and_preview(self):
        self.assertTrue((COMPONENTS_DIR / "bundle.css").is_file())
        folders = {p.name for p in COMPONENTS_DIR.iterdir() if p.is_dir()}
        self.assertEqual(folders, set(COMPONENTS) | {"Cover"})
        for comp in COMPONENTS:
            readme = (COMPONENTS_DIR / comp / "README.md").read_text(encoding="utf-8")
            self.assertTrue(readme.startswith(f"# {comp}\n"), comp)
            body = readme.split("\n", 1)[1].strip()
            first = body.split("\n\n", 1)[0]
            self.assertRegex(first, r"^[A-Z][^#|`\n-].*\.", f"{comp}: first sentence is the summary")
            self.assertRegex(readme, r"(?m)^## When to use$", comp)
            self.assertRegex(readme, r"(?m)^## States$", comp)
            html = self.preview(comp)
            self.assertRegex(html.splitlines()[0], MARKER, comp)
            self.assertIn('group="', html.splitlines()[0], comp)
            for cls in CLASSES[comp]:
                self.assertIn(cls, html, f"{comp} preview uses {cls}")
                self.assertIn("." + cls, (COMPONENTS_DIR / "bundle.css").read_text(encoding="utf-8"), cls)
            self.assertIsNone(re.search(r"<(iframe|frame|object|embed|portal|noscript)\b", html, re.I), comp)
            self.assertLessEqual(len(re.findall(r"<script\b", html, re.I)), 1, comp)
            self.assertLessEqual(len(html.encode("utf-8")), 256 * 1024, comp)
        # The cover is bare: a preview only, not a component.
        self.assertEqual(sorted(p.name for p in (COMPONENTS_DIR / "Cover").iterdir()), ["preview.html"])
        cover = self.preview("Cover")
        m = re.match(r"^<!-- @dsCard height=(\d+) -->$", cover.splitlines()[0])
        self.assertIsNotNone(m)
        self.assertTrue(240 <= int(m.group(1)) <= 360)
        self.assertIn("HiCoach", cover)
        self.assertIn("Coach more. Chase less.", cover)
        self.assertIn("var(--font-display)", cover)

    def test_previews_follow_the_contract(self):
        # A component preview is one root element plus at most one script; the shared demo
        # layout lives in bundle.css (hc-demo-*). Only the cover keeps its own <style>.
        for comp in COMPONENTS:
            html = self.preview(comp)
            self.assertIsNone(re.search(r"<style\b", html, re.I), f"{comp}: <style> in preview")
            body = [n for n in parse_html(html).descendants() if n.tag == "body"]
            self.assertEqual(len(body), 1, comp)
            roots = [c for c in body[0].children if c.tag != "script"]
            self.assertEqual(len(roots), 1, f"{comp}: {len(roots)} root elements")
            self.assertFalse(body[0].text, f"{comp}: loose text in body")
            for cls in set(re.findall(r'class="([^"]*)"', html)):
                for c in cls.split():
                    if "demo" in c:
                        self.assertTrue(c.startswith("hc-demo"), f"{comp}: {c}")
                        self.assertIn("." + c.split("--")[0], (COMPONENTS_DIR / "bundle.css").read_text(encoding="utf-8"), c)

    def test_components_use_tokens_only(self):
        files = [COMPONENTS_DIR / "bundle.css"] + self.all_previews()
        for path in files:
            name = str(path.relative_to(COMPONENTS_DIR))
            raw = path.read_text(encoding="utf-8")
            self.assertIsNone(HEX.search(raw), f"{name}: hex colour {HEX.search(raw)}")
            self.assertIsNone(COLOUR_FUNCS.search(raw), f"{name}: colour function")
            for chunk in css_chunks(path):
                for body in [b for _, b in css_rules(chunk)] or [chunk]:
                    for prop, value in decl_list(body):
                        bare = re.sub(r"var\(--[A-Za-z0-9_.-]+\)", " ", value)
                        self.assertNotIn("var(", bare, f"{name}: var() fallback in {prop}")
                        words = {w.lower() for w in re.findall(r"[A-Za-z]+", bare)}
                        self.assertFalse(words & NAMED_COLOURS, f"{name}: {prop}: {value}")
            for attr, value in SVG_PAINT_ATTR.findall(raw):
                self.assertIn(value, ("none", "currentColor"), f"{name}: {attr}={value!r}")

    def test_status_never_by_colour_alone(self):
        root = parse_html(self.preview("StatusChip"))
        chips = [n for n in root.descendants() if "hc-chip" in n.classes()]
        seen = set()
        for chip in chips:
            mods = [c[len("hc-chip--"):] for c in chip.classes() if c.startswith("hc-chip--")]
            self.assertEqual(len(mods), 1, chip.classes())
            mod = mods[0]
            self.assertIn(mod, STATUSES)
            self.assertEqual(chip.all_text(), STATUSES[mod])
            self.assertTrue(any(d.tag == "svg" for d in chip.descendants()), f"{mod}: icon")
            seen.add(mod)
        self.assertEqual(seen, set(STATUSES))
        # every chip anywhere carries its word
        for path in self.all_previews():
            for n in parse_html(path.read_text(encoding="utf-8")).descendants():
                if any(c.startswith("hc-chip--") for c in n.classes()):
                    self.assertTrue(n.all_text(), f"{path.parent.name}: chip without a word")
        # the series mark is an icon plus the words
        root = parse_html(self.preview("SeriesMark"))
        marks = [n for n in root.descendants() if "hc-series" in n.classes()]
        self.assertTrue(marks)
        self.assertIn("Every Sat", [m.all_text() for m in marks])
        for m in marks:
            self.assertTrue(any(d.tag == "svg" for d in m.descendants()))
            self.assertTrue(m.all_text().startswith("Every "))

    def test_lesson_card_long_name_and_large_text(self):
        html = self.preview("LessonCard")
        root = parse_html(html)
        cards = [n for n in root.descendants() if "hc-lesson-card" in n.classes()]
        self.assertGreaterEqual(len(cards), 3)
        whos = [n.all_text() for n in root.descendants() if "hc-lesson-card__who" in n.classes()]
        self.assertIn(LONG_NAME, whos)
        scaled = [n for n in root.descendants()
                  if re.search(r"font-size:\s*130%", n.attrs.get("style") or "")]
        self.assertTrue(scaled, "a wrapper at 130% text")
        self.assertTrue(any("hc-lesson-card" in d.classes() for s in scaled for d in s.descendants()))
        # a full card: time, who, place, status chip, series mark, the private note
        full = [c for c in cards if all(any(slot in d.classes() for d in c.descendants()) for slot in
                (f"hc-lesson-card__{s}" for s in ("time", "who", "place", "note", "status")))
                and any("hc-series" in d.classes() for d in c.descendants())
                and any("hc-chip" in d.classes() for d in c.descendants())]
        self.assertTrue(full)
        # cards grow rather than clip: no fixed heights, clamps or nowrap on the card
        for sel, body in bundle_rules():
            # icons are sized in em, so they grow with the text: only text boxes are checked
            text_boxes = [s for s in sel.split(",") if "hc-lesson-card" in s
                          and not s.strip().endswith(".hc-icon")]
            if text_boxes:
                d = decls(body)
                for prop in ("height", "max-height", "-webkit-line-clamp", "line-clamp"):
                    self.assertNotIn(prop, d, f"{sel.strip()} sets {prop}")
                self.assertNotEqual(d.get("white-space"), "nowrap", sel)
                self.assertNotIn("hidden", d.get("overflow", ""), sel)

    def test_brand_component_values(self):
        rules = {}
        for sel, body in bundle_rules():
            for s in sel.split(","):
                rules.setdefault(s.strip(), {}).update(decls(body))
        btn = rules[".hc-btn"]
        self.assertEqual(btn["border-radius"], "13px")
        self.assertEqual(btn["min-height"], "44px")
        primary = rules[".hc-btn--primary"]
        self.assertEqual(primary["background"], "var(--emerald500)")
        self.assertEqual(primary["color"], "var(--ink)")
        self.assertEqual(rules[".hc-btn--secondary"]["background"], "var(--paper2)")
        self.assertEqual(rules[".hc-btn--pill"]["border-radius"], "var(--radius-pill)")
        self.assertEqual(rules[".hc-lesson-card"]["border-radius"], "var(--radius-lg)")
        self.assertEqual(rules[".hc-coach-card"]["border-radius"], "var(--radius-lg)")
        pressed = [d for s, d in rules.items() if ".hc-btn--primary" in s and ":active" in s]
        self.assertTrue(pressed and pressed[0]["background"] == "var(--emerald600)")
        disabled = [d for s, d in rules.items() if ".hc-btn" in s and ":disabled" in s]
        self.assertTrue(disabled)
        self.assertEqual(disabled[0]["background"], "var(--paper2)")
        self.assertEqual(disabled[0]["color"], "var(--grey)")
        focus = [d for s, d in rules.items() if ".hc-btn" in s and ":focus-visible" in s]
        self.assertTrue(focus and focus[0]["outline"] == "2px solid var(--emerald700)")
        self.assertNotIn("var(--emerald500)", " ".join(
            d.get("color", "") for d in rules.values()), "emerald text on light is emerald700")

    def test_list_draws_dividers_between_rows(self):
        # .hc-row resets its border, so the divider between rows in an .hc-list must win on
        # specificity (more classes), not on source order alone.
        def specificity(sel):
            return len(re.findall(r"[.:\[]", re.sub(r"::[a-z-]+", "", sel)))

        row_reset = max(specificity(s.strip()) for sel, body in bundle_rules()
                        for s in sel.split(",") if s.strip() == ".hc-row" and "border" in decls(body))
        dividers = [s.strip() for sel, body in bundle_rules() for s in sel.split(",")
                    if s.strip().startswith(".hc-list") and ".hc-row + .hc-row" in s
                    and decls(body).get("border-top") == "1px solid var(--line)"]
        self.assertTrue(dividers, "a divider rule for rows in a list")
        self.assertGreater(max(map(specificity, dividers)), row_reset)
        preview = self.preview("ListRow")
        self.assertRegex(preview, r'class="hc-list">\s*<button class="hc-row')

    def test_icons_are_line_svgs_never_emoji(self):
        emoji = re.compile("[\U0001F300-\U0001FAFF\u2600-\u27BF\u2B50\u2B55]")
        for comp in COMPONENTS:
            html = self.preview(comp)
            self.assertIsNone(emoji.search(visible_html_text(html)), comp)
            for svg in re.findall(r"<svg\b[^>]*>", html):
                if 'class="hc-verified__seal"' in svg:
                    continue
                self.assertIn('stroke="currentColor"', svg, comp)
                self.assertIn('stroke-width="1.8"', svg, comp)
                self.assertIn('stroke-linecap="round"', svg, comp)
                self.assertIn('stroke-linejoin="round"', svg, comp)
                self.assertIn('viewBox="0 0 24 24"', svg, comp)
                self.assertIn('aria-hidden="true"', svg, comp)

    def test_copy_rules(self):
        texts = {}
        for comp in COMPONENTS:
            readme = (COMPONENTS_DIR / comp / "README.md").read_text(encoding="utf-8")
            texts[f"{comp}/README.md"] = visible_markdown_text(readme)
            texts[f"{comp}/preview.html"] = visible_html_text(self.preview(comp))
        texts["Cover/preview.html"] = visible_html_text(self.preview("Cover"))
        for name, text in texts.items():
            self.assertTrue(text.strip(), name)
            self.assertIsNone(re.search(r"\bsessions?\b", text, re.I), name)
            self.assertIsNone(re.search(r"\bclass(es)?\b", text, re.I), name)
            self.assertNotIn("!", text, name)
        # sample coaches are labelled illustrative
        self.assertIn("illustrative", texts["CoachCard/preview.html"].lower())
        # empty states give a next step, never a zero amount
        empty = texts["EmptyStateCard/preview.html"]
        self.assertNotRegex(empty, r"S\$0\b")
        for line in ("Send your first lesson link", "Money from lessons shows here",
                     "Set your hours so students can book", "Invite a student"):
            self.assertIn(line, empty)
        for name in ("EmptyStateCard/README.md", "EmptyStateCard/preview.html"):
            self.assertNotRegex(texts[name], r"(?i)pays S\$|into your wallet", f"{name}: promised income")
        self.assertIn("2 of 6 done", texts["ProgressSteps/preview.html"])
        tabs = texts["TabBar/preview.html"]
        for tab in ("Home", "Schedule", "Students", "Messages", "Wallet"):
            self.assertIn(tab, tabs)

    def test_no_text_below_the_caption_floor(self):
        # Every text size in the bundle lands on 12px (brand caption) or more at the default 16px
        # text size. An em size is relative to its parent, so a part that always sits inside another
        # em-sized part is measured against it (the DOM nesting the previews show).
        parents = {
            ".hc-seg__count": ".hc-seg__item", ".hc-row__value": ".hc-row__trail",
            ".hc-coach-card__rating b": ".hc-coach-card__rating",
            ".hc-coach-card__price b": ".hc-coach-card__price",
            ".hc-row__trail .hc-btn--pill": ".hc-row__trail",
        }
        sizes = {}
        for sel, body in bundle_rules():
            size = decls(body).get("font-size")
            if size:
                for s in sel.split(","):
                    sizes[s.strip()] = size

        def px(sel, size):
            m = re.fullmatch(r"([\d.]+)(px|em)", size)
            if not m:
                return None  # inherit and the like: no size of its own
            value = float(m.group(1))
            if m.group(2) == "px":
                return value
            parent = parents.get(sel)
            base = px(parent, sizes[parent]) if parent in sizes else 16
            return value * base

        for sel, size in sizes.items():
            if sel.endswith(".hc-icon") or ".hc-icon" in sel:
                continue
            value = px(sel, size)
            if value is not None:
                self.assertGreaterEqual(round(value, 2), 12, f"{sel}: {size} is {value:.2f}px")

    def test_destructive_and_small_buttons(self):
        rules = {}
        for sel, body in bundle_rules():
            for s in sel.split(","):
                rules.setdefault(s.strip(), {}).update(decls(body))
        bad = rules[".hc-btn--destructive"]
        self.assertEqual(bad["background"], "var(--paper)")
        self.assertIn("var(--danger)", bad["border"])
        self.assertEqual(bad["color"], "var(--danger)")
        small = rules[".hc-btn--sm"]
        self.assertEqual(small["font-size"], "1em", "small buttons are bodyStrong, 16px")
        root = parse_html(self.preview("Button"))
        destructive = [n for n in root.descendants() if "hc-btn--destructive" in n.classes()]
        self.assertTrue(destructive)
        for n in destructive:
            self.assertNotIn("hc-btn--primary", n.classes(), "destructive is never the primary")
            self.assertRegex(n.all_text(), r"^(Cancel|Set|Remove|Delete)", "a destructive label names the act")

    def test_promoted_components_show_their_states_in_words(self):
        def roots(comp):
            return list(parse_html(self.preview(comp)).descendants())

        # LessonActionBar: icon plus word on every action; the destructive one is Danger plus its word
        items = [n for n in roots("LessonActionBar") if "hc-lesson-actions__item" in n.classes()]
        self.assertGreaterEqual(len(items), 4)
        for n in items:
            self.assertTrue(n.all_text(), "an action has its word")
            self.assertTrue(any(d.tag == "svg" for d in n.descendants()), "and its icon")
        danger = [n.all_text() for n in items if "hc-lesson-actions__item--danger" in n.classes()]
        self.assertIn("Cancel", danger)
        words = [n.all_text() for n in items]
        for action in ("Reschedule", "Message", "Report rain", "Cancel"):
            self.assertIn(action, words)

        # DayStrip: one chosen day; a day off is disabled and says so
        days = [n for n in roots("DayStrip") if "hc-daystrip__day" in n.classes()]
        self.assertTrue([d for d in days if d.attrs.get("aria-pressed") == "true"], "a chosen day")
        off = [d for d in days if d.attrs.get("aria-disabled") == "true"]
        self.assertTrue(off, "a day off")
        for d in off:
            self.assertIn("Day off", d.all_text())
            self.assertNotEqual(d.attrs.get("aria-pressed"), "true")

        # SlotChip: free, chosen (with the word), blocked (with the reason)
        slots = [n for n in roots("SlotChip") if "hc-slot" in n.classes()]
        chosen = [s for s in slots if s.attrs.get("aria-pressed") == "true"]
        self.assertTrue(chosen)
        for s in chosen:
            self.assertIn("Chosen", s.all_text())
        blocked = [s for s in slots if s.attrs.get("aria-disabled") == "true"]
        self.assertTrue(blocked)
        for s in blocked:
            self.assertRegex(s.all_text(), r"^\d{1,2}:\d{2} [ap]m \S", "a blocked time says why")
        self.assertTrue([s for s in slots if s.attrs.get("aria-pressed") == "false"
                         and s.attrs.get("aria-disabled") != "true"], "a free time")

        # RadioRow and Switch: real roles, both states
        radios = [n for n in roots("RadioRow") if "hc-radio" in n.classes()]
        self.assertTrue(all(r.attrs.get("role") == "radio" for r in radios))
        self.assertEqual({r.attrs.get("aria-checked") for r in radios}, {"true", "false"})
        switches = [n for n in roots("Switch") if "hc-switch" in n.classes()]
        self.assertTrue(all(s.attrs.get("role") == "switch" for s in switches))
        self.assertEqual({s.attrs.get("aria-checked") for s in switches} - {None}, {"true", "false"})
        for s in switches:
            sub = [d.all_text() for d in s.descendants() if "hc-switch__sub" in d.classes()]
            state = "On" if s.attrs.get("aria-checked") == "true" else "Off"
            self.assertTrue(sub and sub[0].startswith(state), f"the switch says {state} in words")

    def test_helpers_see_visible_text_only(self):
        html = '<p class="x" title="a session">Book a lesson<!-- class --></p><style>a{b:c!important}</style>'
        self.assertEqual(visible_html_text(html), "Book a lesson")
        self.assertEqual(visible_markdown_text("Use `hc-btn` here").split(), ["Use", "here"])


if __name__ == "__main__":
    unittest.main()
