"""Makes the App Store and Google Play pictures from the app itself, with the sample people.

Nothing here is part of the app. Sizes, 23 Dec 2026: Apple's "Screenshot specifications", and Google's
"Add preview assets" as a search quoted it (the page itself was blocked). Needs `pip install playwright pillow` and
`playwright install chromium`.

1. An empty development database with the sample week in it (backend, Singapore's date decides the week):
     HICOACH_STAGING=1 SAMPLE_COACH_PASSWORD=... bin/rails staging:sample_week
2. No faces and no other company's name in the pictures, and no chat dated ahead (never on a server):
     UPDATE coach_profiles SET photo_url = NULL; UPDATE learners SET photo_url = NULL;
     DELETE FROM calendar_busy_blocks; DELETE FROM calendar_events; DELETE FROM calendar_connections;
     UPDATE messages SET created_at = created_at - interval '4 days' WHERE created_at > now();
     UPDATE users SET whatsapp_number = '+12025550144' WHERE email = 'lisa.moh@example.sg';
3. The site, and the app's web build pointed at it (`flutter build web --dart-define=API_BASE_URL=...`).
4. SAMPLE_COACH_PASSWORD=... python3 mobile/tool/store_pictures.py http://localhost:3118 <folder> student
   then give Daniel a number too (the app asks a coach for one first; with it, the student's chat names WhatsApp):
     UPDATE users SET whatsapp_number = '+12025550143' WHERE email = 'daniel@example.sg';
   and run it again with `coach`.
"""
import base64
import io
import os
import pathlib
import re
import sys

from PIL import Image
from playwright.sync_api import sync_playwright

MOBILE = pathlib.Path(__file__).resolve().parent.parent
ICON = MOBILE / 'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png'
MARK = (MOBILE.parent / 'website/public/assets/img/logo-mark.svg').read_text()

# folder: width and height on the device, pixels per point, how much of the height the words take,
# their size, and the share of the width the screen takes.
SETS = {
    'iphone-6.3-inch': (402, 874, 3, 138, 30, .88),       # 1206 x 2622, required
    'iphone-6.9-inch': (440, 956, 3, 150, 33, .88),       # 1320 x 2868, required without 6.5-inch ones
    'ipad-13-inch': (1032, 1376, 2, 176, 52, .86),        # 2064 x 2752, required
    'android-phone': (432, 768, 2.5, 124, 30, .88),       # 1080 x 1920
    'android-tablet': (800, 1422, 1.8, 176, 44, .86),     # 1440 x 2560, for Google's 7-inch and 10-inch boxes
}

# The line above, the screen, and the buttons to press once it is open.
STUDENT = [
    ('See your next lesson first', '/my/home', []),
    ('Find a coach by sport and area', '/my/find', []),
    ("Choose from your coach's open times", '/my/coaches/daniel-reyes/book', [r'\d:00 to \d+:00 [ap]m$']),
    ('Keep all your lessons in one list', '/my/lessons', []),
    ('Move or cancel a lesson in the app', '/my/lessons', [r'11:00 am']),
    ('Message your coach', '/my/chat/daniel-reyes', []),
]
# No picture of Home or Wallet: they lead with a month's earnings, and a made-up sum reads as a promise.
COACH = [
    ('Every lesson on one calendar', '/schedule', []),
    ('Send a student a lesson link', '/lesson-link', [r'^Alex Tan']),
    ('Set the hours students can book', '/setup/hours?from=settings', []),
    ('Answer lesson requests in the app', '/schedule?show=requests', []),
]
SAMPLE = 'Sample people, places and prices'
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
    # On Singapore time, as a phone here is: elsewhere the app adds "Times are Singapore time."
    return browser.new_context(user_agent=DEVICES[kind]['user_agent'], has_touch=True, timezone_id='Asia/Singapore', **more)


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
    wait(page, 600)
    page.keyboard.type(email)
    page.keyboard.press('Tab')
    wait(page, 600)  # typed at once, the first letters are lost
    page.keyboard.type(os.environ['SAMPLE_COACH_PASSWORD'])
    page.keyboard.press('Enter')
    wait(page, 5000)
    # Without this the pictures would be of the sign-in screen, and nothing would say so.
    if page.get_by_role('button', name='Sign in with email').count() or page.locator('input[type=password]').count():
        page.screenshot(path='sign-in-failed.png')
        raise SystemExit(f'{email} is not signed in: see sign-in-failed.png')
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
        f'<header><h1>{line}</h1><p>{SAMPLE}</p></header><img src="{data(shot, "image/png")}">',
        f'''background: var(--{'ink' if dark else 'paper2'}); color: var(--{'paper' if dark else 'ink'}) }}
        header {{ height: {top}px; padding: 0 {width * .07}px; text-align: center; display: grid; place-content: center;
                 gap: {size * .25}px }}
        h1 {{ font-size: {size * .9}px; line-height: 1.15; text-wrap: balance }}
        p {{ font-size: {max(12, size * .4)}px; letter-spacing: 0; opacity: .75 }}
        img {{ display: block; width: {share * 100}%; margin: 0 auto; border: 1px solid var(--{'ink-line' if dark else 'line'});
              border-bottom: 0; border-radius: {width * .05}px {width * .05}px 0 0 }}'''))
    page.evaluate('document.fonts.ready')
    # JPEG: half the size of a PNG, and neither store takes a see-through picture.
    Image.open(io.BytesIO(page.screenshot())).convert('RGB').save(target, quality=84, optimize=True)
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
    Image.open(io.BytesIO(page.screenshot())).convert('RGB').save(target)
    page.close()


def main(url, folder, only=None):
    out = pathlib.Path(folder)
    with sync_playwright() as p:
        DEVICES.update(p.devices)
        browser = p.chromium.launch()
        out.mkdir(parents=True, exist_ok=True)
        feature_graphic(browser, out / 'google-feature-graphic.png')
        Image.open(ICON).resize((512, 512), Image.LANCZOS).save(out / 'google-icon.png')
        for side, email, screens in SIDES:
            if only not in (None, side):
                continue
            state = sign_in(browser, url, email)
            for name, spec in SETS.items():
                width, height, scale, top, _, share = spec
                (out / name).mkdir(exist_ok=True)
                # The student side keeps a phone's width on an iPad: shown as on an iPad mini, or it is
                # too small to read, and as on a 7-inch Android tablet. The coach side has its menu on the large ones.
                zoom = 744 / width if name.startswith('ipad') and side == 'student' else 600 / width if name.endswith('tablet') and side == 'student' else 1
                # As tall as the part of the picture the screen fills, so its last row shows.
                view = {'width': round(width * zoom), 'height': round((height - top) / share * zoom) + 2}
                context = device(browser, name, viewport=view, device_scale_factor=scale / zoom, storage_state=state)
                page = open_app(context, url)
                for n, (line, path, presses) in enumerate(screens, 1):
                    target = out / name / f'{side}-{n}.jpg'
                    framed(browser, screen(page, path, presses), line, side, spec, target)
                    print(target)
                context.close()
        browser.close()


if __name__ == '__main__':
    main(*sys.argv[1:])
