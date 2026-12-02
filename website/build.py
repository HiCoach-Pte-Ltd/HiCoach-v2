"""Builds the hicoach.app pages into website/public.

The header, footer and every page live here so a change is made once.
Run: python3 website/build.py  (Python 3.12+, no packages needed)
Styles: website/public/assets/css/site.css. Brand rules: docs/brand.md.
"""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
from icons import icon, I, MARK

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'public')
APP_STORE = 'https://apps.apple.com/app/id6743620828'
PLAY = 'https://play.google.com/store/apps/details?id=com.app.hiCoach'
EMAIL = 'hello@hicoach.app'

NAV = [('About', '/about'), ('Roadmap', '/roadmap'), ('Investors', '/investors')]

def header(current):
    links = ''.join(
        f'<li><a href="{h}"{" aria-current=\"page\"" if h == current else ""}>{t}</a></li>' for t, h in NAV)
    mlinks = ''.join(f'<a href="{h}">{t}</a>' for t, h in NAV)
    return f'''<a class="skip-link" href="#main">Skip to content</a>
<header class="site-header">
  <div class="container bar">
    <a class="brand" href="/" aria-label="HiCoach home">{MARK}<span>HiCoach</span></a>
    <nav class="nav" aria-label="Main">
      <ul class="nav-links">{links}</ul>
      <div class="nav-actions">
        <a class="link" href="/#coaches">For coaches</a>
        <a class="btn btn-primary" href="/explore">Find a coach</a>
      </div>
    </nav>
    <details class="menu">
      <summary aria-label="Open menu">{icon(I['menu'])}</summary>
      <div class="menu-panel">{mlinks}<a href="/#coaches">For coaches</a>
        <a class="btn btn-primary" href="/explore">Find a coach</a></div>
    </details>
  </div>
</header>'''

FOOTER = f'''<footer class="site-footer on-dark">
  <div class="container">
    <div class="footer-grid">
      <div style="display:grid;gap:16px;align-content:start">
        <a class="brand" href="/" aria-label="HiCoach home">{MARK}<span>HiCoach</span></a>
        <p>Verified coaches. Seamless booking.</p>
      </div>
      <div><h2>Students</h2><ul>
        <li><a href="/explore">Find a coach</a></li>
        <li><a href="{APP_STORE}">App Store</a></li>
        <li><a href="{PLAY}">Google Play</a></li></ul></div>
      <div><h2>Company</h2><ul>
        <li><a href="/about">About</a></li>
        <li><a href="/roadmap">Roadmap</a></li>
        <li><a href="/investors">Investors</a></li>
        <li><a href="/#coaches">For coaches</a></li></ul></div>
      <div><h2>Help</h2><ul>
        <li><a href="/support">Support</a></li>
        <li><a href="/privacy">Privacy policy</a></li>
        <li><a href="/terms">Terms</a></li></ul></div>
    </div>
    <div class="footer-base">
      <p>© 2026 HiCoach Pte. Ltd. · UEN 202426133D · Singapore</p>
      <p><a href="mailto:{EMAIL}" style="color:inherit">{EMAIL}</a></p>
    </div>
  </div>
</footer>'''

def page(path, title, desc, current, body):
    html = f'''<!doctype html>
<html lang="en-SG">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{title}</title>
<meta name="description" content="{desc}">
<meta name="theme-color" content="#0B1311">
<meta property="og:title" content="{title}">
<meta property="og:description" content="{desc}">
<meta property="og:type" content="website">
<link rel="icon" href="/assets/img/favicon.svg" type="image/svg+xml">
<link rel="preload" href="/assets/fonts/Sora-Bold.woff2" as="font" type="font/woff2" crossorigin>
<link rel="preload" href="/assets/fonts/PlusJakartaSans-Regular.woff2" as="font" type="font/woff2" crossorigin>
<link rel="stylesheet" href="/assets/css/site.css">
</head>
<body>
{header(current)}
<main id="main">
{body}
</main>
{FOOTER}
</body>
</html>
'''
    with open(os.path.join(OUT, path), 'w') as f:
        f.write(html)

def check_list(items):
    return '<ul class="checklist">' + ''.join(f'<li>{icon(I["circle_check"])}<span>{t}</span></li>' for t in items) + '</ul>'

STORE_BUTTONS = f'''<div class="store-links">
  <a class="btn btn-ghost-dark" href="{APP_STORE}">Download on the App Store</a>
  <a class="btn btn-ghost-dark" href="{PLAY}">Get it on Google Play</a>
</div>'''

COACH_CARD = f'''<div class="hero-art">
  <span class="verified float-badge"><span class="seal">{icon('<path d="M20 6 9 17l-5-5" stroke-width="3.4"/>')}</span><span>Verified Coach</span></span>
  <article class="coach-card" aria-label="Example coach profile card">
    <div class="coach-head">
      <div class="avatar" role="img" aria-label="Coach photo"></div>
      <div><div class="coach-name">Daniel Reyes</div><div class="coach-meta">Tennis · 12 years · LTA Level 4</div></div>
    </div>
    <div class="coach-row"><span class="rating" aria-label="Rated 4.9 from 210 reviews">★ 4.9 <span class="muted" style="font-weight:500">(210)</span></span><span class="price">From $60 / hr</span></div>
    <p>Former national-tour player coaching technique, match play and fitness across all levels. First lesson free.</p>
    <div class="coach-actions"><a class="btn btn-primary" href="/explore">Book a lesson</a><a class="btn btn-secondary" href="/explore">Message</a></div>
  </article>
  <p class="illustrative">Illustrative example. Real coaches are on hicoach.app/explore.</p>
</div>'''

# ---------------------------------------------------------------- Home
home = f'''<section class="dark on-dark hero">
  <div class="container hero-grid">
    <div class="hero-copy">
      <p class="eyebrow">Private sports coaching in Singapore</p>
      <h1 class="display">Verified coaches.<br><span class="accent">Seamless booking.</span></h1>
      <p class="lead">The premium marketplace where serious students find reputable coaches, and coaches run their whole business in one place.</p>
      <form class="search" action="/explore" method="get" role="search" aria-label="Find a coach">
        <label>Sport<select name="sport"><option value="tennis">Tennis</option></select></label>
        <label>Near<input name="near" type="text" placeholder="Area or postal code" autocomplete="postal-code"></label>
        <button class="btn btn-primary btn-lg" type="submit">{icon(I['search'])}<span>Search</span></button>
      </form>
      {STORE_BUTTONS}
    </div>
    {COACH_CARD}
  </div>
  <div class="container" style="margin-top:clamp(56px,7vw,96px)">
    <div class="stats">
      <p class="stat"><span class="num">100%</span><span>Verified coaches</span></p>
      <p class="stat"><span class="num">1 app</span><span>Bookings · payments · earnings</span></p>
      <p class="stat"><span class="num">0</span><span>WhatsApp back-and-forth</span></p>
    </div>
  </div>
</section>

<section class="section">
  <div class="container">
    <div class="section-head">
      <p class="eyebrow">Where great coaches meet serious students</p>
      <h2 class="h2">One place to find, book and run coaching.</h2>
    </div>
    <div class="grid-2">
      <article class="card">
        <div class="icon-tile">{icon(I['search'])}</div>
        <p class="eyebrow">Students and parents</p>
        <h3 class="h2" style="font-size:30px">Find better coaches. Train smarter.</h3>
        {check_list(['Browse verified coaches without signing up', 'Book and pay on the web or in the app', 'Packages, credits and reschedules in one place', 'Book for your children from one parent account'])}
        <a class="btn btn-primary card-cta" href="/explore">Find a coach</a>
      </article>
      <article class="card dark on-dark" id="coaches">
        <div class="icon-tile">{icon(I['chart'])}</div>
        <p class="eyebrow">Coaches</p>
        <h3 class="h2" style="font-size:30px">Coach more. Admin less.</h3>
        {check_list(['Payment links: students confirm and pay in one click', 'Bookings, schedules, packages and earnings in one app', 'Paid out every Sunday', 'Fee: 3.4% + $1 per payment'])}
        <div class="store-links card-cta"><a class="btn btn-primary" href="{APP_STORE}">App Store</a><a class="btn btn-ghost-dark" href="{PLAY}">Google Play</a></div>
      </article>
    </div>
  </div>
</section>

<section class="section tint">
  <div class="container">
    <div class="section-head">
      <p class="eyebrow">Roadmap</p>
      <h2 class="h2">What we're building next.</h2>
    </div>
    <div class="grid-4">
      <article class="card theme"><div class="icon-tile">{icon(I['layers'])}</div><h3 class="h3">More sports</h3><p class="muted">Coaches for sports beyond tennis.</p></article>
      <article class="card theme"><div class="icon-tile">{icon(I['link'])}</div><h3 class="h3">Payment links</h3><p class="muted">Coaches send a lesson; students confirm and pay.</p></article>
      <article class="card theme"><div class="icon-tile">{icon(I['calendar'])}</div><h3 class="h3">Calendar sync</h3><p class="muted">Lessons in your Google or Apple calendar.</p></article>
      <article class="card theme"><div class="icon-tile">{icon(I['users'])}</div><h3 class="h3">Family accounts</h3><p class="muted">Parents book and pay for their children.</p></article>
    </div>
    <p style="margin-top:32px"><a href="/roadmap" style="font-weight:600">See the full roadmap →</a></p>
  </div>
</section>

<section class="section">
  <div class="container grid-2">
    <article class="card">
      <p class="eyebrow">About</p>
      <h2 class="h3" style="font-size:26px">A premium home for coaching done right.</h2>
      <p class="muted">In an industry where anyone can call themselves a coach, HiCoach is built on trust, credibility and ease.</p>
      <a href="/about" style="font-weight:600">About HiCoach →</a>
    </article>
    <article class="card">
      <p class="eyebrow">Investors</p>
      <h2 class="h3" style="font-size:26px">Interested in HiCoach?</h2>
      <p class="muted">Company facts, and how to request our investor information.</p>
      <a href="/investors" style="font-weight:600">Investor relations →</a>
    </article>
  </div>
</section>

<section class="cta-band section-tight">
  <div class="container inner">
    <h2 class="h1">Coaching, booked better.</h2>
    <a class="btn btn-ink btn-lg" href="/explore">Find a coach {icon(I['arrow'])}</a>
  </div>
</section>'''
page('index.html', 'HiCoach · Verified coaches. Seamless booking.', 'Find verified private sports coaches in Singapore and book in a few taps. Tennis today, more sports soon.', '/', home)

# ---------------------------------------------------------------- About
about = f'''<section class="page-hero">
  <div class="container">
    <p class="eyebrow">About HiCoach</p>
    <h1 class="h1">A premium home for coaching done <span class="accent">right.</span></h1>
    <p class="lead">In an industry where anyone can call themselves a coach, HiCoach is built on trust, credibility and ease: coaching is verified, booking is effortless, and the business runs itself.</p>
  </div>
</section>
<section class="section" style="padding-top:0">
  <div class="container grid-3">
    <article class="card"><p class="eyebrow">What it is</p><h2 class="h3">Coaching marketplace + business tool</h2><p class="muted">Discover verified coaches, and manage bookings, schedules, packages, payments and earnings in one app.</p></article>
    <article class="card"><p class="eyebrow">Who it serves</p><h2 class="h3">Students of every age</h2><p class="muted">Adult beginners, competitive juniors, parents booking for kids, and freelance coaches who want to coach more and admin less.</p></article>
    <article class="card"><p class="eyebrow">Brand promise</p><h2 class="h3">Find better coaches. Train smarter.</h2><p class="muted">Every coach verified. Every booking seamless. Every lesson backed by a platform built for performance.</p></article>
  </div>
</section>
<section class="section dark on-dark">
  <div class="container">
    <div class="section-head">
      <p class="eyebrow">How we work</p>
      <h2 class="h2">HiCoach is the <span class="accent">trusted</span> way to find, book and learn from coaches who are legitimate, verified and experienced.</h2>
    </div>
    <div class="grid-3">
      <article class="card"><h3 class="h3 accent">Premium</h3><p class="muted">Considered, spacious, never cheap. Quality you can feel.</p></article>
      <article class="card"><h3 class="h3 accent">Verified</h3><p class="muted">Credibility first. Every coach is real, checked and proven.</p></article>
      <article class="card"><h3 class="h3 accent">Trustworthy</h3><p class="muted">Honest, transparent and dependable for parents and pros alike.</p></article>
      <article class="card"><h3 class="h3 accent">Modern</h3><p class="muted">Tech-forward and sharp, without ever feeling cold.</p></article>
      <article class="card"><h3 class="h3 accent">Seamless</h3><p class="muted">Effortless from search to booking to payment. No friction.</p></article>
      <article class="card"><h3 class="h3 accent">Coach-first, student-friendly</h3><p class="muted">Confident for coaches, welcoming for every student.</p></article>
    </div>
  </div>
</section>
<section class="section">
  <div class="container">
    <div class="section-head"><p class="eyebrow">The company</p><h2 class="h2">HiCoach Pte. Ltd.</h2></div>
    <dl class="facts" style="max-width:760px">
      <dt>Registered in</dt><dd>Singapore</dd>
      <dt>UEN</dt><dd>202426133D</dd>
      <dt>Incorporated</dt><dd>30 June 2024</dd>
      <dt>Contact</dt><dd><a href="mailto:{EMAIL}">{EMAIL}</a></dd>
    </dl>
  </div>
</section>'''
page('about.html', 'About · HiCoach', 'HiCoach is the trusted way to find, book and learn from verified coaches in Singapore.', '/about', about)

# ---------------------------------------------------------------- Roadmap
def theme(ic, title, text):
    return f'<article class="card theme"><div class="icon-tile">{icon(I[ic])}</div><span class="tag">Coming soon</span><h2 class="h3">{title}</h2><p class="muted">{text}</p></article>'
roadmap = f'''<section class="page-hero">
  <div class="container">
    <p class="eyebrow">Roadmap</p>
    <h1 class="h1">What we're building.</h1>
    <p class="lead">The next version of HiCoach, by theme. We don't publish dates; each theme ships when it's ready.</p>
  </div>
</section>
<section class="section" style="padding-top:0">
  <div class="container grid-3">
    {theme('layers', 'More sports', 'Coaches can teach more than tennis, each sport with its own rate and packages.')}
    {theme('link', 'Payment links', 'A coach creates a lesson or package and shares a link; the student confirms and pays in one click.')}
    {theme('globe', 'Book on the web', 'Browse, book and pay at hicoach.app/explore, no app needed.')}
    {theme('calendar', 'Calendar sync', 'Lessons appear in your Google or Apple calendar and stay up to date.')}
    {theme('users', 'Family accounts', 'Parents book and pay for their children from one account.')}
    {theme('wallet', 'Earnings in one place', 'Coaches see bookings, payments and weekly payouts together.')}
  </div>
</section>'''
page('roadmap.html', 'Roadmap · HiCoach', 'What HiCoach is building next: more sports, payment links, web booking, calendar sync and family accounts.', '/roadmap', roadmap)

# ---------------------------------------------------------------- Investors
investors = f'''<section class="page-hero">
  <div class="container">
    <p class="eyebrow">Investor relations</p>
    <h1 class="h1">Interested in HiCoach?</h1>
    <p class="lead">HiCoach is a coaching marketplace and business tool: students find verified coaches, and coaches manage bookings, packages, payments and earnings in one app.</p>
  </div>
</section>
<section class="section" style="padding-top:0">
  <div class="container grid-2">
    <article class="card">
      <h2 class="h3">Company facts</h2>
      <dl class="facts">
        <dt>Company</dt><dd>HiCoach Pte. Ltd.</dd>
        <dt>UEN</dt><dd>202426133D</dd>
        <dt>Incorporated</dt><dd>30 June 2024, Singapore</dd>
        <dt>Business</dt><dd>Online marketplace for sports coaches</dd>
      </dl>
    </article>
    <article class="card dark on-dark">
      <div class="icon-tile">{icon(I['mail'])}</div>
      <h2 class="h3">Request investor information</h2>
      <p class="muted">Tell us who you are and what you'd like to know. We'll reply by email and share our investor materials directly.</p>
      <a class="btn btn-primary card-cta" href="mailto:{EMAIL}?subject=Investor%20information%20request">Email investor relations</a>
    </article>
  </div>
</section>'''
page('investors.html', 'Investors · HiCoach', 'Company facts and how to request investor information from HiCoach Pte. Ltd.', '/investors', investors)

# ---------------------------------------------------------------- Support
support = f'''<section class="page-hero">
  <div class="container">
    <p class="eyebrow">Support</p>
    <h1 class="h1">How can we help?</h1>
    <p class="lead">Email us at <a href="mailto:{EMAIL}">{EMAIL}</a> and we'll get back to you. Include the email on your HiCoach account and, for a booking, the coach and lesson date.</p>
  </div>
</section>
<section class="section" style="padding-top:0">
  <div class="container grid-3">
    <article class="card"><div class="icon-tile">{icon(I['calendar'])}</div><h2 class="h3">Bookings and cancellations</h2><p class="muted">Each coach sets their own cancellation window. Reschedule or cancel from the lesson in the app.</p></article>
    <article class="card"><div class="icon-tile">{icon(I['wallet'])}</div><h2 class="h3">Payments and credits</h2><p class="muted">Cards are checked at booking and charged after the lesson. Package credits are used first and last for the period your coach sets.</p></article>
    <article class="card"><div class="icon-tile">{icon(I['shield'])}</div><h2 class="h3">Account and privacy</h2><p class="muted">Read how we handle your data in our <a href="/privacy">privacy policy</a>.</p></article>
  </div>
</section>'''
page('support.html', 'Support · HiCoach', 'Get help with HiCoach bookings, payments and your account.', '/support', support)

DRAFT = '<p class="notice"><strong>Draft for legal review.</strong> This page is not final and must be reviewed before hicoach.app goes live.</p>'

privacy = f'''<section class="page-hero">
  <div class="container">
    <p class="eyebrow">Privacy policy</p>
    <h1 class="h1">Privacy policy</h1>
    {DRAFT}
  </div>
</section>
<section class="section" style="padding-top:0">
  <div class="container prose">
    <p>This policy explains how HiCoach Pte. Ltd. (UEN 202426133D) collects and uses personal data when you use hicoach.app and the HiCoach apps.</p>
    <h2>What we collect</h2>
    <ul>
      <li>Account details: your name, email address, phone number and Google or Apple sign-in ID.</li>
      <li>Profiles: for coaches, the profile picture, showcase video, sports, rates and availability you add; for parents, your children's names.</li>
      <li>Bookings: lessons, locations, notes, reviews, reports and messages.</li>
      <li>Payments: payment records and the reference to your saved card. Card numbers are held by our payment provider, Airwallex, not by HiCoach.</li>
      <li>Calendar: if you connect Google Calendar, the busy times and lesson events needed to keep your calendar in sync.</li>
    </ul>
    <h2>Messages between students and coaches</h2>
    <p>HiCoach staff can read messages between students and coaches, for example to resolve a dispute or to prompt a coach who has stopped replying.</p>
    <h2>How we use it</h2>
    <p>To run bookings and payments, pay coaches, send notifications, provide support, keep the platform safe and improve it.</p>
    <h2>Contact</h2>
    <p>Questions or requests about your data: <a href="mailto:{EMAIL}">{EMAIL}</a>.</p>
  </div>
</section>'''
page('privacy.html', 'Privacy policy · HiCoach', 'How HiCoach collects and uses personal data.', '/privacy', privacy)

terms = f'''<section class="page-hero">
  <div class="container">
    <p class="eyebrow">Terms</p>
    <h1 class="h1">Terms of use</h1>
    {DRAFT}
  </div>
</section>
<section class="section" style="padding-top:0">
  <div class="container prose">
    <p>These terms apply to hicoach.app and the HiCoach apps, operated by HiCoach Pte. Ltd. (UEN 202426133D), Singapore.</p>
    <h2>Bookings</h2>
    <p>Coaches set their rates, availability and cancellation window. A booking is confirmed when the coach accepts it, or, for a lesson the coach creates, when the student confirms it.</p>
    <h2>Payments</h2>
    <p>Payments are processed by Airwallex. Cards are checked at booking, held before the lesson and charged at the lesson's end time. Credits from packages are used before cards.</p>
    <h2>Fees for coaches</h2>
    <p>HiCoach charges coaches 3.4% + $1 on each payment, deducted from the payout. Payouts are made weekly, on Sundays.</p>
    <h2>Contact</h2>
    <p><a href="mailto:{EMAIL}">{EMAIL}</a></p>
  </div>
</section>'''
page('terms.html', 'Terms · HiCoach', 'Terms of use for HiCoach.', '/terms', terms)

notfound = '''<section class="page-hero">
  <div class="container">
    <p class="eyebrow">Page not found</p>
    <h1 class="h1">We couldn't find that page.</h1>
    <p class="lead">It may have moved. <a href="/">Go to the home page</a> or <a href="/explore">find a coach</a>.</p>
  </div>
</section>'''
page('404.html', 'Page not found · HiCoach', 'This page could not be found.', '', notfound)
print('built', sorted(os.listdir(OUT)))
