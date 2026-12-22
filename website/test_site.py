"""Checks for the hicoach.app pages. Run: python3 -m unittest website/test_site.py

- The inner pages are exactly what build.py produces (index.html is the one hand-written page).
- Every page has one h1, a title and a description.
- Internal links point at pages and assets that exist.
- No hex colours in pages (tokens live in assets/css/hicoach.css), apart from the theme-color meta tag.
- Retired headlines and claims the spec doesn't back stay off the site (docs/brand.md).
- The app screens, website/screens.json and the pages agree (tools/screens.py check).
"""
import json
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

    def test_a_shared_link_has_a_whole_preview(self):
        # WhatsApp and the others fetch the picture by its full address: "/share.jpg" shows no picture
        for name in PAGES:
            html = read(name)
            self.assertIn('<meta property="og:image" content="https://hicoach.app/share.jpg">', html, name)
            if name == '404.html':
                self.assertIn('<meta name="robots" content="noindex">', html)
                continue
            address = 'https://hicoach.app/' + name.removesuffix('.html').removesuffix('index')
            self.assertIn(f'<meta property="og:url" content="{address}">', html, name)
            self.assertIn(f'<link rel="canonical" href="{address}">', html, name)
        self.assertTrue(os.path.exists(os.path.join(PUBLIC, 'share.jpg')))

    def test_the_sitemap_lists_every_page(self):
        listed = re.findall(r'<loc>https://hicoach.app/([^<]*)</loc>', read('sitemap.xml'))
        self.assertEqual(sorted(f'{name or "index"}.html' for name in listed), [p for p in PAGES if p != '404.html'])
        self.assertIn('Sitemap: https://hicoach.app/sitemap.xml', read('robots.txt'))

    def test_internal_links_resolve(self):
        rewrites = ('/explore',)  # served by the Rails app through a firebase.json rewrite once the backend is live
        for name in PAGES:
            for href in re.findall(r'(?:href|src)="(/[^"#?]*)', read(name)):
                if href.startswith(rewrites):
                    continue
                path = href.rstrip('/') or '/index'
                target = os.path.join(PUBLIC, path.lstrip('/'))
                self.assertTrue(os.path.exists(target) or os.path.exists(target + '.html'), f'{name}: {href}')

    def test_sign_in_leads_to_a_page_that_exists(self):
        # hicoach.app/home is not served by the website, so "Sign in" must never point at it: the header's
        # word opens /sign-in, and that page and the header's menu send each side to where it signs in
        with open(os.path.join(HERE, 'build.py'), encoding='utf-8') as f:
            source = f.read()
        coach = re.search(r"^COACH_APP = '([^']+)'$", source, re.M).group(1)
        student = re.search(r"^STUDENT_SIGN_IN = '([^']+)'$", source, re.M).group(1)
        for name in PAGES:
            html = read(name)
            self.assertNotRegex(html, r'href="/home["/]', f'{name} links to /home, which the website does not serve')
            header = html.split('<header class="nav">', 1)[1].split('</header>', 1)[0]
            self.assertIn('<a class="nav__link" href="/sign-in">Sign in', header, name)
            self.assertIn(f'<a href="{coach}">Coach<span>', header, name)
            self.assertIn(f'<a href="{student}">Student or parent<span>', header, name)
        choices = re.findall(r'<li><a href="([^"]+)"><span class="rows__name">([^<]+)</span>', read('sign-in.html'))
        self.assertEqual(choices, [(coach, 'Coach'), (student, 'Student or parent')])

    def test_no_hex_colours_outside_theme_color(self):
        for name in PAGES:
            html = re.sub(r'<meta name="theme-color" content="#[0-9A-Fa-f]{6}">', '', read(name))
            self.assertIsNone(re.search(r'#[0-9A-Fa-f]{6}\b', html), name)

    def test_store_links_use_the_official_badges(self):
        # Apple and Google require their own badge artwork for store links, unaltered, with their trademark notice
        html = read('get.html')
        for store, badge, alt in [('https://apps.apple.com/', 'app-store.svg', 'Download on the App Store'),
                                  ('https://play.google.com/', 'google-play.svg', 'Get it on Google Play')]:
            link = re.search(r'<a class="store-badge" href="' + re.escape(store) + r'[^"]*"[^>]*>\s*<img src="/assets/img/stores/'
                             + re.escape(badge) + r'(?:\?v=[0-9a-f]+)?" alt="' + re.escape(alt) + '"', html)
            self.assertIsNotNone(link, f'get.html: no {badge} badge linking to {store}')
            self.assertTrue(os.path.exists(os.path.join(PUBLIC, 'assets/img/stores', badge)), badge)
        self.assertNotRegex(html, r'class="btn[^"]*" href="https://(apps\.apple|play\.google)', 'get.html: a plain button still links to a store')
        self.assertIn('App Store is a service mark of Apple Inc.', html)
        self.assertIn('Google Play and the Google Play logo are trademarks of Google LLC.', html)

    # HiCoach shows tennis lessons only for now: no other sport in the pages or in the app screens
    OTHER_SPORTS = re.compile(r'badminton|squash|shuttle', re.I)

    def test_pages_show_only_tennis(self):
        for name in PAGES:
            self.assertIsNone(self.OTHER_SPORTS.search(read(name)), name)

    @unittest.skipIf(shutil.which('tesseract') is None, 'tesseract is not installed')
    def test_screens_show_only_tennis(self):
        from PIL import Image
        screens = os.path.join(PUBLIC, 'assets', 'screens')
        with tempfile.TemporaryDirectory() as tmp:
            for f in sorted(os.listdir(screens)):
                im = Image.open(os.path.join(screens, f)).convert('L')
                im = im.resize((im.width * 2, im.height * 2))
                png = os.path.join(tmp, 'screen.png')
                im.save(png)
                text = subprocess.run(['tesseract', png, '-'], capture_output=True, text=True).stdout
                self.assertIsNone(self.OTHER_SPORTS.search(text), f'{f}: {self.OTHER_SPORTS.search(text)}')

    def test_policies_are_final_and_can_change_without_notice(self):
        for name in ('terms.html', 'privacy.html'):
            html = read(name)
            self.assertNotIn('Draft for legal review', html, name)
            self.assertIn('at any time and without prior notice', html, name)

    def test_terms_set_out_hicoach_as_a_facilitator_without_coach_fees(self):
        terms = read('terms.html')
        self.assertIn('HiCoach is a facilitator only', terms)
        self.assertIn('not responsible or liable for the acts or omissions of any coach', terms)
        # what coaches pay is set out in the app and the coach agreement, not in the public terms
        body = terms.split('<main', 1)[1].split('</main>', 1)[0]   # the terms themselves, not the site menu
        self.assertNotRegex(body, r'\d+(\.\d+)?\s*%|\$\s*\d')

    def test_firebase_deploys_the_built_site_to_hicoach_app(self):
        here = os.path.dirname(os.path.abspath(__file__))
        with open(os.path.join(here, '.firebaserc')) as f:
            self.assertEqual(json.load(f)['projects']['default'], 'hicoach-app')
        with open(os.path.join(here, 'firebase.json')) as f:
            hosting = json.load(f)['hosting']
        self.assertEqual(os.path.join(here, hosting['public']), PUBLIC)
        # the student web app is the Rails backend on Cloud Run, in Singapore; Firebase refuses to publish a
        # rewrite to a service that doesn't run yet, so the rewrites come back with the backend (README)
        runs = [r['run'] for r in hosting.get('rewrites', []) if 'run' in r]
        for run in runs:
            self.assertEqual((run['serviceId'], run['region']), ('hicoach-backend', 'asia-southeast1'))

    def test_drawn_screens_show_photos_not_initials(self):
        html = read('index.html')
        avatars = re.findall(r'<span class="dr-(?:av|me)[^"]*">(.*?)</span>', html)
        self.assertGreaterEqual(len(avatars), 7)
        for inner in avatars:
            src = re.search(r'<img src="(/assets/img/people/[a-z-]+\.webp)(?:\?v=[0-9a-f]+)?"', inner)
            self.assertIsNotNone(src, f'an avatar shows "{inner}" instead of a photo')
            self.assertTrue(os.path.exists(os.path.join(PUBLIC, src.group(1).lstrip('/'))), src.group(1))

    def test_lesson_photo_boxes_are_filled(self):
        # the striped grey "action photo" placeholders in these screens now hold lesson photos
        from PIL import Image, ImageStat
        boxes = {'coach-requests': (328, 768), 'coach-schedule': (527, 968), 'student-bookings': (381, 821, 1262, 1702)}
        for slot, tops in boxes.items():
            im = Image.open(os.path.join(PUBLIC, 'assets', 'screens', slot + '.webp')).convert('RGB')
            for top in tops:
                box = im.crop((70, top + 12, 190, top + 132))
                saturation = ImageStat.Stat(box.convert('HSV')).mean[1]
                self.assertGreater(saturation, 40, f'{slot} at y={top} still looks like a grey placeholder')

    def test_asset_links_carry_the_file_version(self):
        # browsers keep /assets/ files for an hour; a version tag from the file's content means a new
        # release always loads the new file, never a new page with an old stylesheet or script
        import hashlib
        for page in sorted(f for f in os.listdir(PUBLIC) if f.endswith('.html')):
            html = open(os.path.join(PUBLIC, page), encoding='utf-8').read()
            for url in re.findall(r'(?:href|src)="(/assets/[^"]+)"', html):
                path, _, query = url.partition('?')
                if path.startswith('/assets/fonts/'):
                    # preloads must match the stylesheets' @font-face URLs exactly, or the font downloads twice
                    self.assertEqual(query, '', f'{page}: {url} is a font; it must not be tagged')
                    continue
                with open(os.path.join(PUBLIC, path.lstrip('/')), 'rb') as f:
                    want = hashlib.sha256(f.read()).hexdigest()[:10]
                self.assertEqual(query, f'v={want}', f'{page}: {url} is not tagged with its current version')

    def test_pages_are_always_checked_for_a_fresh_copy(self):
        # clean addresses (/, /about) have no ".html", so the *.html rule alone never reached them
        hosting = json.load(open(os.path.join(HERE, 'firebase.json')))['hosting']
        rules = [(h.get('source'), h.get('regex'), {x['key']: x['value'] for x in h['headers']}) for h in hosting['headers']]
        clean = [r for r in rules if r[1] == '^/[^.]*$']
        self.assertEqual(len(clean), 1, 'a rule for addresses without a file extension')
        self.assertEqual(clean[0][2].get('Cache-Control'), 'no-cache')

    def test_no_dark_strip_across_the_tab_bar(self):
        # coach-requests was cut from the mockup with a black strip between the tab icons and labels
        from PIL import Image
        for f in sorted(os.listdir(os.path.join(PUBLIC, 'assets', 'screens'))):
            if not f.endswith('.webp'):
                continue
            im = Image.open(os.path.join(PUBLIC, 'assets', 'screens', f)).convert('RGB')
            w, h = im.size
            for y in range(h - 120, h):
                row = [im.getpixel((x, y)) for x in range(0, w, 6)]
                dark = sum(1 for p in row if sum(p) < 200)
                self.assertLess(dark, len(row) * 0.9, f'{f}: a dark strip across the foot at y={y}')

    def test_retired_and_unbacked_copy_stays_off(self):
        banned = [
            'Find better coaches. Train smarter.', 'The smarter way to book sports coaching.',
            'Where great coaches meet serious students.', 'Coaching, booked better.',
            'first session free', 'first lesson free', 'paid on booking',
            # cancelling in time is free, weather gives back the time not played, not every coach is verified,
            # and a card is charged when the lesson ends (docs/requirements.md)
            'they get the lesson back as credits', 'gets one credit', 'every coach is real', 'paid, waiting for the coach',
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
