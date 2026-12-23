"""Checks the header's drop-down menus in a real browser.
Run: python3 -m unittest website/test_nav.py   (needs: pip install playwright; playwright install chromium)

On a computer a menu opens on hover. Clicking a link in it must close it, so the person sees the
part of the page they clicked; it opens again the next time the pointer comes back.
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
MENU_SHOWN = "() => getComputedStyle(document.querySelector('.nav__item .nav__menu')).visibility"


class CleanAddresses(http.server.SimpleHTTPRequestHandler):
    """Serves /sign-in from sign-in.html, as Firebase Hosting does (firebase.json, cleanUrls)."""

    def translate_path(self, path):
        found = super().translate_path(path)
        return found + '.html' if not os.path.exists(found) and os.path.exists(found + '.html') else found

    def log_message(self, *args):
        pass


@unittest.skipIf(sync_playwright is None, 'playwright is not installed')
class NavMenuTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        handler = functools.partial(CleanAddresses, directory=PUBLIC)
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

    def open_product_menu(self, page):
        page.hover('.nav__links .nav__item:first-child > .nav__link')
        page.wait_for_timeout(450)
        self.assertEqual(page.evaluate(MENU_SHOWN), 'visible', 'hovering Product opens its menu')

    def test_clicking_a_menu_link_closes_the_menu_and_shows_the_section(self):
        page = self.browser.new_page(viewport={'width': 1480, 'height': 880})
        page.goto(self.url, wait_until='networkidle')
        self.open_product_menu(page)
        page.click('.nav__menu a[href="#packages"]')
        page.wait_for_timeout(900)
        self.assertEqual(page.evaluate(MENU_SHOWN), 'hidden', 'the menu closes after a click')
        top = page.evaluate("document.querySelector('#packages').getBoundingClientRect().top")
        self.assertLess(abs(top), 200, 'the page shows the section that was clicked')
        page.close()

    def test_the_menu_opens_again_after_the_pointer_leaves_and_comes_back(self):
        page = self.browser.new_page(viewport={'width': 1480, 'height': 880})
        page.goto(self.url, wait_until='networkidle')
        self.open_product_menu(page)
        page.click('.nav__menu a[href="#packages"]')
        page.mouse.move(700, 600)
        page.wait_for_timeout(300)
        self.open_product_menu(page)
        page.close()

    def test_clicking_sign_in_opens_the_page_with_both_ways_in(self):
        page = self.browser.new_page(viewport={'width': 1480, 'height': 880})
        page.goto(self.url, wait_until='networkidle')
        page.click('.nav__item--signin > .nav__link')
        page.wait_for_load_state('networkidle')
        self.assertEqual(page.url, self.url + 'sign-in')
        self.assertEqual(page.inner_text('h1'), 'Sign in to HiCoach')
        self.assertEqual(page.locator('main .rows--links .rows__name').all_inner_texts(), ['Coach', 'Student or parent'])
        self.assertEqual(page.locator('main .rows--links .rows__value').all_inner_texts(), ['Sign in', 'Sign in'])
        page.close()

    def test_on_a_phone_sign_in_is_a_row_of_the_menu_that_opens_the_page(self):
        page = self.browser.new_page(viewport={'width': 390, 'height': 844})
        page.goto(self.url, wait_until='networkidle')
        page.click('.nav__toggle')
        page.click('.nav__item--signin > .nav__link')
        page.wait_for_load_state('networkidle')
        self.assertEqual(page.url, self.url + 'sign-in')
        rows = page.eval_on_selector_all('main .rows--links a', 'els => els.map(a => a.getBoundingClientRect().height)')
        self.assertEqual(len(rows), 2)
        self.assertTrue(all(h >= 48 for h in rows), f'each way in is a tap target of 48px or more: {rows}')
        self.assertLessEqual(page.evaluate('document.documentElement.scrollWidth'), 390, 'no sideways scroll')
        page.close()

    def test_on_a_small_phone_zoomed_in_the_menu_button_is_on_the_screen(self):
        for width in (319, 240):  # a phone 360px wide, zoomed to 150%, has a page of 240px
            page = self.browser.new_page(viewport={'width': width, 'height': 500})
            for name in ('', 'sign-in'):
                page.goto(self.url + name, wait_until='networkidle')
                button = page.eval_on_selector('.nav__toggle', 'b => b.getBoundingClientRect().right')
                self.assertLessEqual(button, width, f'/{name} at {width}px: the menu button is off the screen')
                self.assertLessEqual(page.evaluate('document.documentElement.scrollWidth'), width, f'/{name} at {width}px scrolls sideways')
                page.click('.nav__toggle')
                self.assertTrue(page.is_visible('.nav__item--signin > .nav__link'))
                self.assertTrue(page.is_visible('.nav__actions .btn--primary'), 'Get the app is in the open menu')
            page.close()


if __name__ == '__main__':
    unittest.main()
