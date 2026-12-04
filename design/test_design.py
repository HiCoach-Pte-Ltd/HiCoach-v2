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
    "eyebrow": (12, 16, 600, 0.08, "body"),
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
        self.assertEqual(len(brand), 21)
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


if __name__ == "__main__":
    unittest.main()
