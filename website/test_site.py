"""Checks for the hicoach.app pages. Run: python3 -m unittest website/test_site.py

- The inner pages are exactly what build.py produces (index.html is the one hand-written page).
- Every page has one h1, a title and a description.
- Internal links point at pages and assets that exist.
- No hex colours in pages (tokens live in assets/css/hicoach.css), apart from the theme-color meta tag.
- Retired headlines and claims the spec doesn't back stay off the site (docs/brand.md).
- The app screens, website/screens.json and the pages agree (tools/screens.py check).
"""
import os
import re
import subprocess
import sys
import tempfile
import shutil
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
PUBLIC = os.path.join(HERE, 'public')
PAGES = sorted(f for f in os.listdir(PUBLIC) if f.endswith('.html'))


def read(name):
    with open(os.path.join(PUBLIC, name), encoding='utf-8') as f:
        return f.read()


class SiteTest(unittest.TestCase):
    def test_pages_match_build_output(self):
        with tempfile.TemporaryDirectory() as tmp:
            copy = os.path.join(tmp, 'website')
            shutil.copytree(HERE, copy, ignore=shutil.ignore_patterns('__pycache__', '.taste-skill'))
            subprocess.run([sys.executable, os.path.join(copy, 'build.py')], check=True, capture_output=True)
            for name in PAGES:
                with open(os.path.join(copy, 'public', name), encoding='utf-8') as f:
                    self.assertEqual(f.read(), read(name), f'{name} is out of date: run python3 website/build.py')

    def test_every_page_has_title_description_and_one_h1(self):
        for name in PAGES:
            html = read(name)
            self.assertRegex(html, r'<title>[^<]+</title>', name)
            self.assertRegex(html, r'<meta name="description" content="[^"]+">', name)
            self.assertEqual(len(re.findall(r'<h1[ >]', html)), 1, name)

    def test_internal_links_resolve(self):
        rewrites = ('/explore',)  # served by the Rails app through firebase.json rewrites
        for name in PAGES:
            for href in re.findall(r'(?:href|src)="(/[^"#?]*)', read(name)):
                if href.startswith(rewrites):
                    continue
                path = href.rstrip('/') or '/index'
                target = os.path.join(PUBLIC, path.lstrip('/'))
                self.assertTrue(os.path.exists(target) or os.path.exists(target + '.html'), f'{name}: {href}')

    def test_no_hex_colours_outside_theme_color(self):
        for name in PAGES:
            html = re.sub(r'<meta name="theme-color" content="#[0-9A-Fa-f]{6}">', '', read(name))
            self.assertIsNone(re.search(r'#[0-9A-Fa-f]{6}\b', html), name)

    def test_retired_and_unbacked_copy_stays_off(self):
        banned = [
            'Find better coaches. Train smarter.', 'The smarter way to book sports coaching.',
            'Where great coaches meet serious students.', 'Coaching, booked better.',
            'first session free', 'first lesson free', 'paid on booking',
        ]
        for name in PAGES:
            text = read(name).lower()
            for phrase in banned:
                self.assertNotIn(phrase.lower(), text, f'{name}: "{phrase}"')

    def test_screens_line_up(self):
        sys.path.insert(0, os.path.join(HERE, 'tools'))
        import screens
        self.assertEqual(screens.problems(), [])

    def test_booked_hour_is_a_lesson(self):
        for name in PAGES:
            text = re.sub(r'<[^>]+>', ' ', read(name))
            self.assertIsNone(re.search(r'\b(session|class)\b', text, re.I), name)


if __name__ == '__main__':
    unittest.main()
