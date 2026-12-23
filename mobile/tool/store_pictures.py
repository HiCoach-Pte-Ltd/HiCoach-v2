"""Makes the App Store and Google Play pictures from the app itself, with the sample people.

Nothing here is part of the app. Sizes, 23 Dec 2026: Apple's "Screenshot specifications", and Google's
"Add preview assets" as a search quoted it (the page itself was blocked). Needs `pip install playwright` and `playwright install chromium`.

1. An empty development database with the sample week in it (backend, Singapore's date decides the week):
     HICOACH_STAGING=1 SAMPLE_COACH_PASSWORD=... bin/rails staging:sample_week
   and a WhatsApp number for daniel@example.sg and lisa.moh@example.sg, or the app asks for one first.
   Before that week's Saturday its chats are dated ahead: move messages.created_at back a few days.
2. The site, and the app's web build pointed at it (`flutter build web --dart-define=API_BASE_URL=...`).
3. SAMPLE_COACH_PASSWORD=... python3 mobile/tool/store_pictures.py http://localhost:3118 <folder> student
   then give Daniel a showcase video (coach_profiles.video_key), so Home doesn't ask for one, and run it
   again with `coach`.
"""
import base64
import os
import pathlib
import re
import sys

from playwright.sync_api import sync_playwright

MOBILE = pathlib.Path(__file__).resolve().parent.parent
MARK = (MOBILE.parent / 'website/public/assets/img/logo-mark.svg').read_text()

# folder: width and height on the device, pixels per point, how much of the height the words take,
# their size, and the share of the width the screen takes.
SETS = {
    'iphone-6.3-inch': (402, 874, 3, 138, 30, .88),       # 1206 x 2622, required
    'iphone-6.9-inch': (440, 956, 3, 150, 33, .88),       # 1320 x 2868, required without 6.5-inch ones
    'ipad-13-inch': (1032, 1376, 2, 176, 52, .86),        # 2064 x 2752, required
    'android-phone': (432, 768, 2.5, 124, 30, .88),       # 1080 x 1920
}

# The line above, the screen, and the buttons to press once it is open.
STUDENT = [
    ('See your next lesson first', '/my/home', []),
    ('Find a coach by sport and area', '/my/find', []),
    ("Choose from your coach's open times", '/my/coaches/daniel-reyes/book', [r'8:00 to 9:00 am$']),
    ('Keep all your lessons in one list', '/my/lessons', []),
    ('Move or cancel a lesson in the app', '/my/lessons', [r'11:00 am']),
    ('Message your coach', '/my/chat/daniel-reyes', []),
]
COACH = [
    ('Your lessons and your month on one screen', '/home', []),
    ('Every lesson on one calendar', '/schedule', []),
    ('Send a student a lesson link', '/lesson-link', [r'^Alex Tan']),
    ('See what you earned, month by month', '/wallet?show=earnings', []),
]
DEVICES = {}
SIDES = [('student', 'lisa.moh@example.sg', STUDENT), ('coach', 'daniel@example.sg', COACH)]


def data(path_or_bytes, kind):
    raw = path_or_bytes if isinstance(path_or_bytes, bytes) else path_or_bytes.read_bytes()
    return f'data:{kind};base64,{base64.b64encode(raw).decode()}'


def page_html(body, css):
    sora = data(MOBILE / 'assets/fonts/Sora-Bold.ttf', 'font/ttf')
    # Colours: docs/brand.md (Ink, Paper, Paper 2, Line).
    return f'''<style>@font-face {{ font-family: Sora; src: url({sora}) }}
      :root {{ --ink: #0B1311; --paper: #F6FAF8; --paper2: #EEF3F0; --line: #DDE6E1; --ink-line: #22312C }}
      * {{ margin: 0; box-sizing: border-box }}
      body {{ font-family: Sora; letter-spacing: -.03em; overflow: hidden; height: 100vh; {css} </style>{body}'''


def wait(page, ms=2500):
    page.wait_for_timeout(ms)


def device(browser, name, **more):
    """A phone or tablet, so the app draws itself as it does there (no ring around the first button)."""
    kind = 'Pixel 7' if name.startswith('android') else 'iPhone 15'
    return browser.new_context(user_agent=DEVICES[kind]['user_agent'], has_touch=True, **more)


def open_app(context, url):
    page = context.new_page()
    page.goto(url)
    wait(page, 4000)
    # Turns on the names screen readers use, by which the buttons are found. A phone wants its middle pressed.
    page.evaluate('''() => {
      const on = document.querySelector('flt-semantics-placeholder'), box = on.getBoundingClientRect();
      on.dispatchEvent(new MouseEvent('click', { bubbles: true,
        clientX: box.x + box.width / 2, clientY: box.y + box.height / 2 }));
    }''')
    page.locator('flt-semantics').first.wait_for(state='attached', timeout=8000)
    return page


def sign_in(browser, url, email):
    context = device(browser, 'iphone', viewport={'width': 402, 'height': 874})
    page = open_app(context, url)
    page.get_by_role('button', name='Sign in with email').click()
    wait(page, 1200)
    page.locator('input').first.click()
    page.keyboard.type(email)
    page.keyboard.press('Tab')
    page.keyboard.type(os.environ['SAMPLE_COACH_PASSWORD'])
    page.keyboard.press('Enter')
    wait(page, 5000)
    state = context.storage_state()
    context.close()
    return state


def button(page, name):
    return page.get_by_role('button', name=re.compile(name)).first


def screen(page, path, presses):
    page.evaluate('path => { location.hash = "#" + path }', path)
    wait(page)
    close = button(page, '^Close for now')  # the pop-up for requests waiting
    if close.count():
        close.tap()
        wait(page, 800)
    # Fingers only: a mouse or a key would draw a ring around the focused button.
    for name in presses:
        if not button(page, name).count():  # below the edge of a short phone
            size = page.viewport_size
            page.context.new_cdp_session(page).send('Input.synthesizeScrollGesture', {
                'x': size['width'] / 2, 'y': size['height'] / 2, 'yDistance': -230, 'gestureSourceType': 'touch'})
            wait(page)
        button(page, name).tap(timeout=8000)
        wait(page)
    page.evaluate('document.activeElement?.blur()')
    wait(page, 600)
    return page.screenshot()


def framed(browser, shot, line, side, spec, target):
    width, height, scale, top, size, share = spec
    dark = side == 'coach'
    context = browser.new_context(viewport={'width': width, 'height': height}, device_scale_factor=scale)
    page = context.new_page()
    page.set_content(page_html(
        f'<h1>{line}</h1><img src="{data(shot, "image/png")}">',
        f'''background: var(--{'ink' if dark else 'paper2'}); color: var(--{'paper' if dark else 'ink'}) }}
        h1 {{ height: {top}px; padding: 0 {width * .07}px; font-size: {size}px; line-height: 1.2; text-align: center;
             text-wrap: balance; display: grid; place-items: center }}
        img {{ display: block; width: {share * 100}%; margin: 0 auto; border: 1px solid var(--{'ink-line' if dark else 'line'});
              border-bottom: 0; border-radius: {width * .05}px {width * .05}px 0 0 }}'''))
    page.evaluate('document.fonts.ready')
    page.screenshot(path=target)
    context.close()


def feature_graphic(browser, target):
    # White on Ink: docs/brand.md, Logo, "Reversed".
    page = browser.new_page(viewport={'width': 1024, 'height': 500})
    page.set_content(page_html(
        f'<div>{MARK.replace("#09C07A", "#fff")}<b>HiCoach</b></div><p>Book lessons with coaches in Singapore</p>',
        '''background: var(--ink); color: var(--paper); display: grid; place-content: center; justify-items: center; gap: 20px }
        div { display: flex; align-items: center; gap: 12px } svg { width: 150px } b { font-size: 112px }
        p { font-size: 32px; letter-spacing: -.02em }'''))
    page.evaluate('document.fonts.ready')
    page.screenshot(path=target)
    page.close()


def main(url, folder, only=None):
    out = pathlib.Path(folder)
    with sync_playwright() as p:
        DEVICES.update(p.devices)
        browser = p.chromium.launch()
        out.mkdir(parents=True, exist_ok=True)
        feature_graphic(browser, out / 'google-feature-graphic.png')
        for side, email, screens in SIDES:
            if only not in (None, side):
                continue
            state = sign_in(browser, url, email)
            for name, spec in SETS.items():
                width, height, scale, top, _, share = spec
                (out / name).mkdir(exist_ok=True)
                # The student side keeps a phone's width on an iPad: shown as on an iPad mini, or it is
                # too small to read. The coach side has its menu on the large one.
                zoom = 744 / width if name.startswith('ipad') and side == 'student' else 1
                # As tall as the part of the picture the screen fills, so its last row shows.
                view = {'width': round(width * zoom), 'height': round((height - top) / share * zoom) + 2}
                context = device(browser, name, viewport=view, device_scale_factor=scale / zoom, storage_state=state)
                page = open_app(context, url)
                for n, (line, path, presses) in enumerate(screens, 1):
                    target = out / name / f'{side}-{n}.png'
                    framed(browser, screen(page, path, presses), line, side, spec, target)
                    print(target)
                context.close()
        browser.close()


if __name__ == '__main__':
    main(*sys.argv[1:])
