"""Builds the hicoach.app inner pages into website/public.

public/index.html is the home page, written by hand on the taste-skill kit (public/assets/kit,
MIT licence). It is also the one source of the header and the footer: this script copies both
out of it, so the nav and the footer change in one place. Run: python3 website/build.py
(Python 3.12+, no packages). Styles: assets/kit/system.css, assets/css/hicoach.css (the brand
layer, docs/brand.md) and assets/css/pages.css (inner pages only).
"""
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, 'public')
SITE = 'https://hicoach.app'
APP_STORE = 'https://apps.apple.com/sg/app/hicoach/id6743620828'
PLAY = 'https://play.google.com/store/apps/details?id=com.app.hiCoach'
EMAIL = 'hello@hicoach.app'
COACH_APP = 'https://coach.hicoach.app'
# Where students and parents sign in. Until v2 opens this is the test site; then it is /home on hicoach.app
# itself (README, "When the backend is on Cloud Run"). The header in public/index.html carries the same address.
STUDENT_SIGN_IN = 'https://hicoach-backend-staging-139369729295.asia-southeast1.run.app/home'

with open(os.path.join(OUT, 'index.html'), encoding='utf-8') as f:
    HOME = f.read()


def cut(start, end):
    return HOME[HOME.index(start):HOME.index(end) + len(end)]


def site_links(html):
    """The home page's links point at its own sections (#lessons); inner pages point at /#lessons."""
    html = html.replace('class="nav__logo" href="#top"', 'class="nav__logo" href="/"')
    return re.sub(r'href="#(?!top")', 'href="/#', html)


HEADER = site_links(cut('<header class="nav">', '</header>'))
FOOTER = site_links(cut('<footer class="footer closing', '</footer>')).replace(' g2m"', '"')  # inner pages: the footer as tall as it is, not two phone screens
SCRIPTS = '''<script type="module" src="/assets/kit/system.js"></script>
<script type="module" src="/assets/kit/motion/motion.js"></script>
<script src="/assets/js/nav.js" defer></script>'''


# The pages search engines should list, for sitemap.xml: every page made here but the 404.
LISTED = ['']


def page(path, title, desc, body, current=None):
    header = HEADER
    if path == '404.html':
        address = '<meta name="robots" content="noindex">'
    else:
        name = path.removesuffix('.html')
        LISTED.append(name)
        address = f'''<meta property="og:url" content="{SITE}/{name}">
<link rel="canonical" href="{SITE}/{name}">'''
    if current:
        header = header.replace(f'<a href="{current}">', f'<a href="{current}" aria-current="page">', 1)
    html = f"""<!doctype html>
<html lang="en-SG" data-type="software" data-radius="soft" data-buttons="pill" data-motion>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>{title}</title>
<meta name="description" content="{desc}">
<meta property="og:type" content="website">
<meta property="og:title" content="{title}">
<meta property="og:description" content="{desc}">
{address}
<meta property="og:site_name" content="HiCoach">
<meta property="og:image" content="{SITE}/share.jpg">
<meta property="og:image:width" content="1200">
<meta property="og:image:height" content="630">
<meta name="twitter:card" content="summary_large_image">
<link rel="icon" href="/assets/img/favicon.svg" type="image/svg+xml">
<meta name="theme-color" content="#F6FAF8">
<meta name="site-kind" content="software">
<meta name="page-type" content="software">
<link rel="preload" href="/assets/fonts/Sora-SemiBold.woff2" as="font" type="font/woff2" crossorigin>
<link rel="preload" href="/assets/fonts/PlusJakartaSans-Regular.woff2" as="font" type="font/woff2" crossorigin>
<link rel="stylesheet" href="/assets/kit/system.css">
<link rel="stylesheet" href="/assets/kit/ui/cards.css">
<link rel="stylesheet" href="/assets/kit/motion/motion.css">
<link rel="stylesheet" href="/assets/css/hicoach.css">
<link rel="stylesheet" href="/assets/css/pages.css">
</head>
<body>
{header}

<main id="top" class="page-flow">
{body}
</main>

{FOOTER}

{SCRIPTS}
</body>
</html>
"""
    with open(os.path.join(OUT, path), 'w', encoding='utf-8') as f:
        f.write(html)


def head(h1, lead='', extra=''):
    lead_html = f'\n        <p class="t-lead span-7">{lead}</p>' if lead else ''
    return f'''  <section class="section page-head">
    <div class="wrap">
      <div class="grid grid--top">
        <h1 class="span-8">{h1}</h1>{lead_html}{extra}
      </div>
    </div>
  </section>'''


def rows(items):
    """A ruled list: a name, one line, a value at the right (system.css .rows)."""
    out = []
    for name, text, value in items:
        line = f'<p>{text}</p>' if text else ''
        val = f'<span class="rows__value">{value}</span>' if value else ''
        out.append(f'<li><span class="rows__name">{name}</span>{line}{val}</li>')
    return '<ul class="rows">' + ''.join(out) + '</ul>'


def block(h2, content, aside=''):
    """A section: the h2 on the left five columns, its content from the split line."""
    aside_html = f'\n          <p class="t-lead">{aside}</p>' if aside else ''
    return f'''  <section class="section">
    <div class="wrap">
      <div class="grid grid--top">
        <div class="span-5 stack-4">
          <h2>{h2}</h2>{aside_html}
        </div>
        <div class="span-7 start-6">
          {content}
        </div>
      </div>
    </div>
  </section>'''


# ---------------------------------------------------------------- About
about = '\n'.join([
    head('Built for coaches who want to coach more and admin less',
         'Most coaches are great at coaching and stuck doing everything else: chasing payments, '
         'juggling schedules in chats, guessing at the season ahead. HiCoach runs that side for them.'),
    block('What HiCoach is', rows([
        ('A business tool for coaches', 'Profile, students, lessons, payments, calendar sync, insights and a '
         'nightly brief, with a marketplace that puts coaches in front of new students.', ''),
        ('Independent coaches first', 'Freelance coaches across sports, from solo pros to small teams. Students '
         'and parents book, pay and follow their lessons through it.', ''),
        ('Coach more. Chase less.', 'More students, less admin, paid on time, and decisions backed by your own data.', ''),
    ])),
    block('How HiCoach works with coaches', rows([
        ('Professional', 'A tool coaches are proud to run their business on.', ''),
        ('Smart', 'It tells you what is coming before you have to ask.', ''),
        ('Trustworthy', 'Clear about money and data: coaches and parents always know where they stand.', ''),
        ('Verified', 'A coach who shows HiCoach their ID and coaching certificate gets the “Verified Coach” badge.', ''),
        ('Coach-first, student-friendly', 'Built around the coach’s business, welcoming for every student.', ''),
    ])),
    block('HiCoach Pte. Ltd.', rows([
        ('Registered in', '', 'Singapore'),
        ('UEN', '', '202426133D'),
        ('Incorporated', '', '30 June 2024'),
        ('Contact', '', f'<a class="link" href="mailto:{EMAIL}">{EMAIL}</a>'),
    ])),
])
page('about.html', 'About HiCoach: the business app for coaches',
     'Who builds HiCoach, the business app for independent sports coaches in Singapore.', about, '/about')

# ---------------------------------------------------------------- Roadmap
roadmap = '\n'.join([
    head('HiCoach roadmap', 'The next version of HiCoach, by theme. We don’t publish dates; each theme ships when it’s ready.'),
    block('For coaches', rows([
        ('Instant lesson requests', 'A notification the moment a student requests a lesson, with Accept and Decline right there.', 'Coming soon'),
        ('Nightly brief', 'Every evening at 8 pm, a brief of your lessons tomorrow.', 'Coming soon'),
        ('Calendar sync', 'Lessons go on your Google or Apple calendar; your own events block your availability.', 'Coming soon'),
        ('Coach insights', 'Earnings, hours taught, cancellations and rain-outs month by month, and students who haven’t booked in a while.', 'Coming soon'),
        ('Booking from chat', 'Send a booking card in the chat; the student picks a time and books, or opens your schedule from the conversation.', 'Coming soon'),
        ('Wallet', 'Your earnings collect in your wallet; withdraw in the app and the money reaches your bank on the next Sunday.', 'Coming soon'),
        ('More sports', 'Teach more than tennis, each sport with its own rate and packages.', 'Coming soon'),
    ])),
    block('For students and parents', rows([
        ('Book on the web', 'Browse, book and pay at hicoach.app/explore, no app needed.', 'Coming soon'),
        ('Payment links', 'A coach creates a lesson or package and shares a link; the student confirms and pays in one click.', 'Coming soon'),
        ('Family accounts', 'Parents book and pay for their children from one account.', 'Coming soon'),
    ])),
])
page('roadmap.html', 'HiCoach roadmap: what ships next',
     'What HiCoach is building next: lesson request alerts, a nightly brief, calendar sync, insights, payment links and more.',
     roadmap, '/roadmap')

# ---------------------------------------------------------------- Investors
investors = '\n'.join([
    head('HiCoach investor relations',
         'HiCoach is a business app for coaches: they get found by new students, manage students and lessons, '
         'get paid and plan around their own data. Students and parents book and pay through it.'),
    block('Company facts', rows([
        ('Company', '', 'HiCoach Pte. Ltd.'),
        ('UEN', '', '202426133D'),
        ('Incorporated', '', '30 June 2024, Singapore'),
        ('Business', '', 'Online marketplace for sports coaches'),
    ]) + f'''
          <div class="btn-row page-cta"><a class="btn btn--secondary" href="mailto:{EMAIL}?subject=Investor%20information%20request">Email investor relations</a></div>''',
        'Tell us who you are and what you’d like to know. We reply by email and share our investor materials directly.'),
])
page('investors.html', 'HiCoach investor relations: company facts',
     'Company facts and how to request investor information from HiCoach Pte. Ltd.', investors, '/investors')

# ---------------------------------------------------------------- Support
support = '\n'.join([
    head('HiCoach support',
         f'Email us at <a class="link" href="mailto:{EMAIL}">{EMAIL}</a>. Include the email on your HiCoach '
         'account and, for a booking, the coach and the lesson date.'),
    block('Common questions', rows([
        ('Bookings and cancellations', 'Each coach sets their own cancellation window. Reschedule or cancel from the lesson’s page, in the app or on hicoach.app.', ''),
        ('Payments and credits', 'Cards are checked at booking and charged after the lesson. Package credits are used before your card.', ''),
        ('Account and privacy', 'Read how we handle your data in our <a class="link" href="/privacy">privacy policy</a>.', ''),
    ])),
])
page('support.html', 'HiCoach support: bookings, payments and accounts',
     'Get help with HiCoach bookings, payments and your account.', support, '/support')

def prose(h1, body):
    return f'''{head(h1)}
  <section class="section">
    <div class="wrap">
      <div class="prose">
{body}
      </div>
    </div>
  </section>'''


privacy = prose('HiCoach privacy policy', f'''        <p>This policy explains how HiCoach Pte. Ltd. (UEN 202426133D) collects and uses personal data when you use hicoach.app and the HiCoach apps.</p>
        <h2>What we collect</h2>
        <ul>
          <li>Account details: your name, email address, phone number and Google or Apple sign-in ID.</li>
          <li>Profiles: for coaches, the profile picture, showcase video, sports, rates and availability you add; for parents, your children’s names.</li>
          <li>Bookings: lessons, locations, notes, reviews, reports and messages.</li>
          <li>Payments: payment records and the reference to your saved card. Card numbers are held by our payment provider, Airwallex, not by HiCoach.</li>
          <li>Calendar: if you connect Google Calendar or turn on Apple Calendar in the iPhone app, the busy times and lesson events needed to keep your calendar in sync (see Google Calendar and Apple Calendar, below).</li>
          <li>Visits to a coach’s booking page: when the page was opened. So that we can count how many different people visited, your browser keeps a made-up number for a year, like a cloakroom ticket. It tells us that the same visitor came back, not who they are: it does not contain your name or contact details, and it is not linked to your account. Coaches see only how many people visited.</li>
        </ul>
        <h2>Google Calendar</h2>
        <p>Connecting Google Calendar is optional. If you connect it:</p>
        <ul>
          <li>What HiCoach reads: the list of your calendars, so you can choose which ones count, and the times you are busy in the calendars you choose. HiCoach does not read what your events are called or what they say.</li>
          <li>What HiCoach writes: a calendar named HiCoach in your Google Calendar, with your lessons and group classes in it. HiCoach only adds, changes and deletes events in that calendar.</li>
          <li>How it is used: only to keep your lessons and your calendar in step. For a coach, busy times block those times from being booked; students see that a time isn’t free, never why. For a student, busy times are shown only to you, as “Busy for you” on a coach’s booking page; your coach doesn’t see them.</li>
          <li>HiCoach does not sell this data, use it for advertising, or use it to train AI models. People at HiCoach only look at it to fix a problem you ask us about, for security, or where the law requires it.</li>
          <li>Disconnecting: you can disconnect at any time in HiCoach, or in your Google Account’s settings. HiCoach then removes your upcoming lessons from your Google Calendar and deletes the busy times and the access it held.</li>
        </ul>
        <p>HiCoach’s use and transfer to any other app of information received from Google APIs will adhere to the <a class="link" href="https://developers.google.com/terms/api-services-user-data-policy">Google API Services User Data Policy</a>, including the Limited Use requirements.</p>
        <h2>Apple Calendar</h2>
        <p>Turning on Apple Calendar is optional. You turn it on in the HiCoach iPhone app. If you turn it on:</p>
        <ul>
          <li>What the app reads, on your iPhone: the times you are busy over the next 12 weeks in the calendars you choose (a coach chooses; for a student it is the iPhone’s main calendar). Events marked as free, all-day events, and events you declined or that were cancelled don’t count. Only the start and end times are sent to HiCoach. What your events are called or say, where they are and who is invited never leave your iPhone.</li>
          <li>What HiCoach writes: a calendar named HiCoach on your iPhone, with your lessons and group classes in it. HiCoach only adds, changes and deletes events in that calendar. The app also sends HiCoach what is in that calendar, so HiCoach can tell whether you moved or deleted one of its events; HiCoach uses it only for that check and doesn’t keep it. If your iPhone keeps its calendars in iCloud, the HiCoach calendar is kept there too, under your agreement with Apple.</li>
          <li>How it is used: only to keep your lessons and your calendar in step. For a coach, busy times block those times from being booked; students see that a time isn’t free, never why. For a student, busy times are shown only to you, as “Busy for you” on a coach’s booking page; your coach doesn’t see them.</li>
          <li>HiCoach does not sell this data, use it for advertising, or use it to train AI models. People at HiCoach only look at it to fix a problem you ask us about, for security, or where the law requires it.</li>
          <li>Turning it off: HiCoach keeps your busy times only while Apple Calendar is on. You can turn it off at any time in the app or on hicoach.app. Turning it off, or signing out of the app on that iPhone, deletes the busy times HiCoach held and takes the HiCoach calendar off your iPhone; if the app can’t do that at once, for example because calendar access was taken away, it does it the next time it can. You can also take away the app’s calendar access in your iPhone’s Settings.</li>
        </ul>
        <h2>Messages between students and coaches</h2>
        <p>HiCoach staff can read messages between students and coaches, for example to resolve a dispute or to prompt a coach who has stopped replying. Staff can also send a message in a chat; it is always shown as sent by HiCoach.</p>
        <h2>WhatsApp numbers</h2>
        <p>We ask coaches and students for a WhatsApp number when they sign up, so that each can reach the other on WhatsApp. A coach’s number is shown to students who have a lesson, a lesson link or a chat with that coach. A student’s number, or the parent’s for a child’s lesson, is shown to coaches the student has a lesson or a chat with. HiCoach staff can see both. Numbers are not shown on public pages.</p>
        <h2>How we use it</h2>
        <p>To run bookings and payments, pay coaches, send notifications, provide support, keep the platform safe and improve it.</p>
        <h2>Changes to this policy</h2>
        <p>HiCoach may change this policy at any time and without prior notice. Changes take effect as soon as they are posted on this page.</p>
        <h2>Contact</h2>
        <p>Questions or requests about your data: <a class="link" href="mailto:{EMAIL}">{EMAIL}</a>.</p>''')
page('privacy.html', 'HiCoach privacy policy', 'How HiCoach collects and uses personal data.', privacy)

terms = prose('HiCoach terms of use', f'''        <p>These terms apply to hicoach.app and the HiCoach apps, operated by HiCoach Pte. Ltd. (UEN 202426133D), Singapore.</p>
        <h2>HiCoach’s role</h2>
        <p>HiCoach provides software that coaches use to run their coaching business: their bookings, payments, packages and messages with students. HiCoach is a facilitator only. It does not provide coaching, employ or supervise coaches, or take part in lessons, and it is not a party to the arrangement between a coach and a student.</p>
        <p>Coaches are independent. Each coach is solely responsible for their lessons and their conduct, for the accuracy of their profile, and for any qualifications, licences, insurance and venue bookings their coaching needs. Any check HiCoach makes on a coach, such as verification, is limited and is not an endorsement or a guarantee of the coach’s skill, conduct or safety.</p>
        <h2>Responsibility for coaches’ conduct</h2>
        <p>To the fullest extent permitted by law, HiCoach is not responsible or liable for the acts or omissions of any coach, or for any loss, injury or damage arising from a lesson or from dealings between a coach and a student. Nothing in these terms excludes or limits any liability that cannot be excluded or limited under Singapore law.</p>
        <p>If you have a concern about a coach, tell us at <a class="link" href="mailto:{EMAIL}">{EMAIL}</a>.</p>
        <h2>Bookings</h2>
        <p>Coaches set their rates, availability and cancellation window. A booking is confirmed when the coach accepts it, or, for a lesson the coach creates, when the student confirms it.</p>
        <h2>Payments</h2>
        <p>Payments are processed by Airwallex. Cards are checked at booking, held before the lesson and charged at the lesson’s end time. Credits from packages are used before cards.</p>
        <h2>Coach payouts</h2>
        <p>A coach’s earnings, less HiCoach’s fee, go into the coach’s wallet in the app. Wallet balances are held by Airwallex. A coach withdraws from the wallet in the app, and the withdrawal is paid out on the next Sunday.</p>
        <h2>Changes to these terms and our policies</h2>
        <p>HiCoach may change these terms and any of its policies, including the privacy policy, at any time and without prior notice. Changes take effect as soon as they are posted on hicoach.app. If you keep using HiCoach after a change, you accept it.</p>
        <h2>Contact</h2>
        <p><a class="link" href="mailto:{EMAIL}">{EMAIL}</a></p>''')
page('terms.html', 'HiCoach terms of use', 'Terms of use for HiCoach.', terms)

# ---------------------------------------------------------------- Get the app (every "Get the app" button lands here)
# A phone goes straight to its store; a desktop sees both store links.
# The stores' own badges, unaltered (Apple and Google allow no home-made versions), shown at the same height
# with at least a quarter of their height clear around them, and the trademark notice both stores ask for.
STORES = f'''
        <div class="page-stores">
          <div class="store-badges">
            <a class="store-badge" href="{APP_STORE}"><img src="/assets/img/stores/app-store.svg" alt="Download on the App Store" width="156" height="52"></a>
            <a class="store-badge" href="{PLAY}"><img src="/assets/img/stores/google-play.svg" alt="Get it on Google Play" width="175" height="52"></a>
          </div>
          <p class="store-legal t-small">Apple and the Apple logo are trademarks of Apple Inc., registered in the U.S. and other countries. App Store is a service mark of Apple Inc. Google Play and the Google Play logo are trademarks of Google LLC.</p>
        </div>'''
get = f'''{head('Get the HiCoach app', 'The coach app is on the App Store and Google Play. Students can also book on the web at hicoach.app/explore.', STORES)}
  <script>
    (function () {{
      var ua = navigator.userAgent || '';
      var to = /iPhone|iPad|iPod/.test(ua) ? '{APP_STORE}' : /Android/.test(ua) ? '{PLAY}' : null;
      if (to) location.replace(to);
    }})();
  </script>'''
page('get.html', 'Get the HiCoach app: App Store and Google Play',
     'Download HiCoach, the business app for sports coaches, from the App Store or Google Play.', get)

# ---------------------------------------------------------------- Sign in (the header's "Sign in" lands here)
# Coaches and students sign in at different places, so the page is the choice between the two: each row is
# one link, the whole row tappable.
def choices(items):
    out = []
    for name, text, href, go in items:
        out.append(f'<li><a href="{href}"><span class="rows__name">{name}</span><p>{text}</p>'
                   f'<span class="rows__value">{go}</span></a></li>')
    return '<ul class="rows rows--links">' + ''.join(out) + '</ul>'


signin = '\n'.join([
    head('Sign in to HiCoach', 'Coaches and students sign in at different places.'),
    block('Are you a…', choices([
        ('Coach', 'Manage your lessons, get paid and get found by new students.', COACH_APP, 'Sign in'),
        ('Student or parent', 'Find the right coach, manage your child’s lessons and earn card points when you pay.',
         STUDENT_SIGN_IN, 'Sign in'),
    ]) + '''
          <p class="page-cta">A coach without an account yet? <a class="link" href="/get">Get the app</a></p>'''),
])
page('sign-in.html', 'Sign in to HiCoach: coaches, students and parents',
     'Sign in to HiCoach as a coach, or as a student or parent.', signin)

notfound = head('That page isn’t here',
                'It may have moved. <a class="link" href="/">Go to the home page</a> or <a class="link" href="/explore">find a coach</a>.')
page('404.html', 'Page not found: HiCoach', 'This page could not be found.', notfound)

with open(os.path.join(OUT, 'sitemap.xml'), 'w', encoding='utf-8') as f:
    f.write('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
            + ''.join(f'  <url><loc>{SITE}/{name}</loc></url>\n' for name in LISTED) + '</urlset>\n')

print('built', sorted(f for f in os.listdir(OUT) if f.endswith('.html')))


# ---------------------------------------------------------------- Asset versions
# Browsers keep /assets/ files for an hour (firebase.json). Every link to one carries ?v= and the
# first 10 characters of its content's SHA-256, so a release always loads the new files with the
# new page, never a new page with last hour's stylesheet. Run on every page, the home page included.
def version_assets():
    import hashlib

    def tag(m):
        path = m.group(2)
        with open(os.path.join(OUT, path.lstrip('/')), 'rb') as f:
            v = hashlib.sha256(f.read()).hexdigest()[:10]
        return f'{m.group(1)}="{path}?v={v}"'

    for name in sorted(os.listdir(OUT)):
        if not name.endswith('.html'):
            continue
        file = os.path.join(OUT, name)
        with open(file, encoding='utf-8') as f:
            html = f.read()
        new = re.sub(r'(href|src)="(/assets/(?!fonts/)[^"?]+)(?:\?v=[0-9a-f]+)?"', tag, html)
        # fonts stay untagged: the stylesheets' @font-face URLs are untagged, so a tagged preload would
        # download each font twice; fonts never change and are kept a year (firebase.json)
        new = re.sub(r'(href="/assets/fonts/[^"?]+)\?v=[0-9a-f]+"', r'\1"', new)
        if new != html:
            with open(file, 'w', encoding='utf-8') as f:
                f.write(new)


version_assets()
