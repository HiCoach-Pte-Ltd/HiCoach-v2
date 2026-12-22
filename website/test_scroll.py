"""Checks the scroll-driven app screens on the home page in a real browser.
Run: python3 -m unittest website/test_scroll.py   (needs: pip install playwright; playwright install chromium)

While a section is pinned, scrolling must always move something in the phone, so the page never looks
stuck, and the picture must follow the scroll position at once rather than catch up afterwards.
"""
import functools
import http.server
import os
import threading
import unittest

try:
    from playwright.sync_api import sync_playwright
except ImportError:  # the static-page tests still run without a browser
    sync_playwright = None

PUBLIC = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'public')
STEP = 20            # pixels scrolled between samples
IDLE_LIMIT = 0.25    # the longest stretch with nothing moving, as a share of the window's height

# what the phone shows: every screen's transform and visibility, the active step and the reel's row
STATE = """() => {
  const sec = (s) => document.querySelector(s);
  const shots = [...document.querySelectorAll('.tour__screen > *, .reel .device__screen img')]
    .map((i) => getComputedStyle(i).transform + getComputedStyle(i).visibility).join('|');
  const row = getComputedStyle(sec('.reel__row')).transform;
  const step = [...document.querySelectorAll('.tour__count')].map((c) => c.textContent).join();
  return shots + '#' + row + '#' + step;
}"""


def frames(page, n=2):
    page.evaluate('n => new Promise(r => { const f = k => k ? requestAnimationFrame(() => f(k - 1)) : r(); f(n); })', n)


@unittest.skipIf(sync_playwright is None, 'playwright is not installed')
class ScrollTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=PUBLIC)
        handler.log_message = lambda *a: None
        cls.server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), handler)
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()
        cls.url = f'http://127.0.0.1:{cls.server.server_address[1]}/'
        cls.pw = sync_playwright().start()
        cls.browser = cls.pw.chromium.launch()

    @classmethod
    def tearDownClass(cls):
        cls.browser.close()
        cls.pw.stop()
        cls.server.shutdown()
        cls.server.server_close()

    def walk(self, width, height, selector):
        """Scroll through one pinned section; return the samples (scroll position, state, settled state)."""
        page = self.browser.new_page(viewport={'width': width, 'height': height})
        page.goto(self.url, wait_until='networkidle')
        top, length = page.evaluate(f"""() => {{ const s = document.querySelector('{selector}');
            return [s.getBoundingClientRect().top + scrollY, s.offsetHeight - innerHeight]; }}""")
        samples = []
        for y in range(int(top), int(top + length) + 1, STEP):
            page.evaluate(f'scrollTo(0, {y})')
            frames(page, 2)
            now = page.evaluate(STATE)
            samples.append((y, now))
        # settling: the last sample must not change if we wait
        page.wait_for_timeout(400)
        settled = page.evaluate(STATE)
        count = page.evaluate(f"document.querySelector('{selector} .tour__count')?.textContent")
        page.close()
        return samples, settled, count, height

    def longest_idle(self, samples):
        longest = run = 0
        for (_, a), (_, b) in zip(samples, samples[1:]):
            run = run + STEP if a == b else 0
            longest = max(longest, run)
        return longest

    def check(self, width, height, selector):
        samples, settled, count, vh = self.walk(width, height, selector)
        idle = self.longest_idle(samples)
        self.assertLessEqual(idle, vh * IDLE_LIMIT, f'{selector} at {width}px: {idle}px of scrolling with nothing moving')
        self.assertEqual(samples[-1][1], settled, f'{selector} at {width}px: the picture is still catching up with the scroll')
        return count

    def test_the_first_screens_button_is_never_covered(self):
        # between a phone and a computer the picture once lay over "Get the app" (found 23 Dec 2026)
        for width, height in ((390, 844), (640, 900), (768, 1024), (820, 1180), (1000, 700), (1024, 768), (1280, 900)):
            page = self.browser.new_page(viewport={'width': width, 'height': height})
            page.goto(self.url, wait_until='networkidle')
            covered = page.evaluate("""() => { const b = document.querySelector('.hero__cta .btn'); b.scrollIntoView({ block: 'center' });
                const r = b.getBoundingClientRect(); return !b.contains(document.elementFromPoint(r.x + r.width / 2, r.y + r.height / 2)); }""")
            page.close()
            self.assertFalse(covered, f'"Get the app" is covered at {width} x {height}')

    # the three phone tours: the coach app, payment links and booking from chat; each ends on its last step
    TOURS = {'#tour': '04 / 04', '#links': '04 / 04', '#chat': '04 / 04'}

    def test_tours_desktop(self):
        for selector, last in self.TOURS.items():
            self.assertEqual(self.check(1440, 900, selector), last, selector)

    def test_tours_phone(self):
        for selector, last in self.TOURS.items():
            self.assertEqual(self.check(390, 844, selector), last, selector)

    def test_reel_desktop(self):
        self.check(1440, 900, '.reel')

    def test_reel_phone(self):
        self.check(390, 844, '.reel')

    def test_drawn_chats_have_no_empty_space_at_the_top(self):
        """A drawn chat is filled with its history right up to the header, as a real conversation is,
        rather than a few messages under a block of empty screen."""
        for width, height in [(1440, 900), (390, 844)]:
            page = self.browser.new_page(viewport={'width': width, 'height': height})
            page.goto(self.url, wait_until='networkidle')
            gaps = page.evaluate("""() => [...document.querySelectorAll('.dr-thread')].map((t) => {
              const top = t.getBoundingClientRect().top + parseFloat(getComputedStyle(t).paddingTop);
              const em = parseFloat(getComputedStyle(t).fontSize);
              return [t.closest('.drawn').getAttribute('aria-label'), (t.firstElementChild.getBoundingClientRect().top - top) / em];
            })""")
            page.close()
            self.assertGreaterEqual(len(gaps), 4)
            for label, gap in gaps:
                self.assertLessEqual(gap, 0.5, f'at {width}px, "{label}": {gap:.1f}em of empty space above the messages')

    def test_reel_ends_inside_the_margin(self):
        """At the end of the reel the last phone stops with the same margin on the right as the heading has
        on the left, so it is never cut off or pressed against the edge of the screen."""
        for width, height in [(390, 844), (545, 900), (1024, 768), (1440, 900), (1920, 1080)]:
            page = self.browser.new_page(viewport={'width': width, 'height': height})
            page.goto(self.url, wait_until='networkidle')
            left, right = page.evaluate("""() => {
              const s = document.querySelector('#students');
              scrollTo(0, s.getBoundingClientRect().top + scrollY + s.offsetHeight - innerHeight);
              return new Promise(r => requestAnimationFrame(() => requestAnimationFrame(() => {
                const last = [...s.querySelectorAll('.reel__item')].at(-1).getBoundingClientRect();
                r([s.querySelector('.reel__head h2').getBoundingClientRect().left,
                   document.documentElement.clientWidth - last.right]);
              })));
            }""")
            page.close()
            self.assertAlmostEqual(right, left, delta=2, msg=f'at {width}px the last phone is {right:.0f}px from the edge, the heading {left:.0f}px')


if __name__ == '__main__':
    unittest.main()
