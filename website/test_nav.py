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


@unittest.skipIf(sync_playwright is None, 'playwright is not installed')
class NavMenuTest(unittest.TestCase):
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


if __name__ == '__main__':
    unittest.main()
