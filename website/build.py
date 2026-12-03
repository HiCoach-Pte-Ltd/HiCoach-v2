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
    return f"""<a class="skip-link" href="#main">Skip to content</a>
<header class="site-header">
  <div class="container bar">
    <a class="brand" href="/" aria-label="HiCoach home">{MARK}<span>HiCoach</span></a>
    <nav class="nav" aria-label="Main">
      <ul class="nav-links">{links}</ul>
      <div class="nav-actions">
        <a class="link" href="/explore">Find a coach</a>
        <a class="btn btn-primary" href="/#get-the-app">Get the app</a>
      </div>
    </nav>
    <details class="menu">
      <summary aria-label="Open menu">{icon(I['menu'])}</summary>
      <div class="menu-panel">{mlinks}<a href="/explore">Find a coach</a>
        <a class="btn btn-primary" href="/#get-the-app">Get the app</a></div>
    </details>
  </div>
</header>"""

FOOTER = f"""<footer class="site-footer on-dark">
  <div class="container">
    <div class="footer-grid">
      <div style="display:grid;gap:16px;align-content:start">
        <a class="brand" href="/" aria-label="HiCoach home">{MARK}<span>HiCoach</span></a>
        <p>Coach more. Chase less.</p>
      </div>
      <div><h2>Coaches</h2><ul>
        <li><a href="{APP_STORE}">App Store</a></li>
        <li><a href="{PLAY}">Google Play</a></li>
        <li><a href="/roadmap">What's coming</a></li></ul></div>
      <div><h2>Students</h2><ul>
        <li><a href="/explore">Find a coach</a></li>
        <li><a href="/support">Bookings and payments</a></li></ul></div>
      <div><h2>Company</h2><ul>
        <li><a href="/about">About</a></li>
        <li><a href="/investors">Investors</a></li>
        <li><a href="/support">Support</a></li>
        <li><a href="/privacy">Privacy policy</a></li>
        <li><a href="/terms">Terms</a></li></ul></div>
    </div>
    <div class="footer-base">
      <p>© 2026 HiCoach Pte. Ltd. · UEN 202426133D · Singapore</p>
      <p><a href="mailto:{EMAIL}" style="color:inherit">{EMAIL}</a></p>
    </div>
  </div>
</footer>"""

def page(path, title, desc, current, body):
    html = f"""<!doctype html>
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
"""
    with open(os.path.join(OUT, path), 'w') as f:
        f.write(html)

def check_list(items):
    return '<ul class="checklist">' + ''.join(f'<li>{icon(I["circle_check"])}<span>{t}</span></li>' for t in items) + '</ul>'

def store_buttons(primary=False, extra=''):
    first = 'btn-primary' if primary else 'btn-ghost-dark'
    return f"""<div class="store-links{extra}">
  <a class="btn {first} btn-lg" href="{APP_STORE}">Download on the App Store</a>
  <a class="btn btn-ghost-dark btn-lg" href="{PLAY}">Get it on Google Play</a>
</div>"""

APP_ICON = f'<span class="app-icon" aria-hidden="true">{MARK}</span>'

# The coach's assistant (deck p.05): a lesson request and the nightly brief.
# Contents follow docs/requirements.md: the brief lists tomorrow's lessons at 8 pm.
def brief_row(time, who, what):
    return f'<li><span class="time">{time}</span><span><strong>{who}</strong><br>{what}</span></li>'

ASSISTANT = f"""<div class="hero-art assistant">
  <article class="notif" aria-label="Example lesson request notification">
    <div class="notif-top">{APP_ICON}<span>HiCoach</span><span class="when">now</span></div>
    <div>
      <p class="notif-title">New lesson request</p>
      <p class="notif-body">Marcus Koh · Sat, 10:00 am · Tennis, 60 min</p>
    </div>
    <div class="notif-actions"><span class="btn btn-primary btn-sm">Accept</span><span class="btn btn-secondary btn-sm">Decline</span></div>
  </article>
  <article class="brief" aria-label="Example nightly brief">
    <p class="eyebrow">{icon(I['moon'])}<span>Nightly brief · 8:00 pm</span></p>
    <p class="brief-title">Tomorrow: 4 lessons, first at <span class="nowrap">8:00 am.</span></p>
    <ul class="brief-list">
      {brief_row('8:00 am', 'Ethan Lim', 'Tennis, 60 min · Bishan')}
      {brief_row('10:00 am', 'Wei Ling Tan', 'Tennis, 90 min · Kallang')}
      {brief_row('4:00 pm', 'Aarav Shah', 'Tennis, 60 min · Bukit Timah')}
      {brief_row('6:00 pm', 'Chloe Ng', 'Tennis, 60 min · Tampines')}
    </ul>
    <p class="brief-foot">Swipe to dismiss</p>
  </article>
  <p class="illustrative">Illustrative example</p>
</div>"""

COACH_CARD = f"""<div class="hero-art">
  <span class="verified float-badge"><span class="seal">{icon('<path d="M20 6 9 17l-5-5" stroke-width="3.4"/>')}</span><span>Verified Coach</span></span>
  <article class="coach-card" aria-label="Example coach profile card">
    <div class="coach-head">
      <div class="avatar" role="img" aria-label="Coach photo"></div>
      <div><div class="coach-name">Daniel Reyes</div><div class="coach-meta">Tennis · 12 years · LTA Level 4</div></div>
    </div>
    <div class="coach-row"><span class="rating" aria-label="Rated 4.9 from 210 reviews">★ 4.9 <span class="muted" style="font-weight:500">(210)</span></span><span class="price">From $60 / hr</span></div>
    <p>Former national-tour player coaching technique, match play and fitness across all levels.</p>
    <div class="coach-actions"><a class="btn btn-primary" href="/explore">Book a lesson</a><a class="btn btn-secondary" href="/explore">Message</a></div>
  </article>
  <p class="illustrative">Illustrative example. Real coaches are on hicoach.app/explore.</p>
</div>"""

def compare_row(today, after):
    return (f'<div class="compare-row" role="row"><p class="before" role="cell">{icon(I["x"])}<span>{today}</span></p>'
            f'<p class="after" role="cell">{icon(I["circle_check"])}<span>{after}</span></p></div>')

def job(ic, title, text):
    return f'<article class="card job"><div class="icon-tile">{icon(I[ic])}</div><h3 class="h3">{title}</h3><p class="muted">{text}</p></article>'

def insight_student(name, last):
    return f'<li><span><strong>{name}</strong><br><span class="muted">Last lesson {last}</span></span><span class="btn btn-secondary btn-sm">Message</span></li>'

# ---------------------------------------------------------------- Home
home = f"""<section class="dark on-dark hero">
  <div class="container hero-grid">
    <div class="hero-copy">
      <p class="eyebrow">The business tool for coaches</p>
      <h1 class="display">Run your coaching like a <span class="accent">real business.</span></h1>
      <p class="lead">Get in front of more clients, manage students and lessons with ease, get paid without chasing, never miss a request, and plan around real data.</p>
      {store_buttons(primary=True)}
      <p class="hero-aside">Looking for a coach? <a href="/explore">Browse coaches on hicoach.app/explore {icon(I['arrow'])}</a></p>
    </div>
    {ASSISTANT}
  </div>
</section>

<section class="section">
  <div class="container">
    <div class="section-head">
      <p class="eyebrow">The positioning</p>
      <h2 class="h2">HiCoach turns a coaching side hustle into a coaching business.</h2>
    </div>
    <div class="compare" role="table" aria-label="Coaching today compared with HiCoach">
      <div class="compare-row compare-head" role="row"><p role="columnheader">Today</p><p role="columnheader">With HiCoach</p></div>
      {compare_row('New clients only by word of mouth', 'A profile in front of students searching now')}
      {compare_row('Schedules scattered across chats', 'Students, lessons and packages in one place')}
      {compare_row('Chasing students for payment', 'Students pay through HiCoach; payouts to your account every Sunday')}
      {compare_row('Guessing at the season ahead', 'Plans built on your own history and data')}
    </div>
  </div>
</section>

<section class="section tint">
  <div class="container">
    <div class="section-head">
      <p class="eyebrow">What HiCoach does</p>
      <h2 class="h2">Six jobs, one app.</h2>
    </div>
    <div class="grid-3">
      {job('search', 'Get found', 'A verified profile, with your photo and a showcase video, in front of students searching for a coach.')}
      {job('users', 'Manage students', 'Students, lessons, packages and recurring lessons in one place.')}
      {job('wallet', 'Get paid', 'Students pay through HiCoach, by card or with package credits. Payouts every Sunday.')}
      {job('bell', 'Instant alerts', 'A real notification the moment a student requests a lesson, and reminders until you answer.')}
      {job('calendar', 'Calendar sync', 'Lessons go on your calendar; your own events block your availability.')}
      {job('chart', 'Brief and insights', 'A brief of tomorrow every evening, and your numbers month by month to plan your season.')}
    </div>
    <p class="note">Students still discover, book and pay through HiCoach. That's how coaches get found and paid.</p>
  </div>
</section>

<section class="section">
  <div class="container feature">
    <div class="feature-copy">
      <p class="eyebrow">Calendar sync</p>
      <h2 class="h2">Your calendar, always right, without touching it.</h2>
      <p class="lead">Connect Google Calendar or Apple Calendar once.</p>
      {check_list(['<strong>No double entry.</strong> Every confirmed lesson appears on your calendar, and cancellations and reschedules update it.', '<strong>No double booking.</strong> Add anything to your calendar and students see you’re unavailable.'])}
    </div>
    <div class="sync" aria-label="How calendar sync works">
      <article class="sync-box">
        <div class="sync-label">{APP_ICON}<h3 class="h3">HiCoach</h3></div>
        <p class="muted">Lessons, bookings and the availability students see.</p>
      </article>
      <div class="sync-flow">
        <p>{icon(I['arrow'])}<span>New lessons are logged for you</span></p>
        <p>{icon(I['arrow_left'])}<span>Your events block that time</span></p>
      </div>
      <article class="sync-box">
        <div class="sync-label"><span class="icon-tile">{icon(I['calendar'])}</span><h3 class="h3">Your calendar</h3></div>
        <p class="muted">Personal plans, other jobs, family time: whatever you already keep there.</p>
      </article>
    </div>
  </div>
</section>

<section class="section tint">
  <div class="container feature reverse">
    <div class="feature-copy">
      <p class="eyebrow">Insights</p>
      <h2 class="h2">Plan with real data, not guesswork.</h2>
      <p class="lead">Your own history, month by month, so you know when to push for bookings and when to take a break.</p>
      {check_list(['Earnings, hours taught and how full your schedule was', 'Cancellations and rain-outs', 'Students who haven’t booked in 30 days, one tap from a message', 'Students with unused package credits'])}
    </div>
    <div class="hero-art">
      <article class="insight" aria-label="Example insights screen">
        <p class="eyebrow">Insights · November</p>
        <div class="insight-stats">
          <p><span class="num">$4,820</span><span>Earnings</span></p>
          <p><span class="num">64</span><span>Hours taught</span></p>
          <p><span class="num">78%</span><span>Schedule booked</span></p>
        </div>
        <div>
          <p class="insight-title">3 students haven't booked in 30 days</p>
          <ul class="insight-list">
            {insight_student('Ethan Lim', '21 Oct')}
            {insight_student('Priya Nair', '18 Oct')}
            {insight_student('Jun Hao Lee', '9 Oct')}
          </ul>
        </div>
      </article>
      <p class="illustrative on-light">Illustrative example</p>
    </div>
  </div>
</section>

<section class="section dark on-dark">
  <div class="container hero-grid">
    <div class="hero-copy">
      <p class="eyebrow">For students and parents</p>
      <h2 class="h1">Verified coaches. <span class="accent">Seamless booking.</span></h2>
      <p class="lead">Find a coach, book and pay, and follow every lesson, on the web or in the app.</p>
      {check_list(['Browse coaches without signing up', 'Book and pay at hicoach.app/explore or in the app', 'Packages, credits and reschedules in one place', 'Book for your children from one parent account'])}
      <form class="search" action="/explore" method="get" role="search" aria-label="Find a coach">
        <label>Sport<select name="sport"><option value="tennis">Tennis</option></select></label>
        <label>Near<input name="near" type="text" placeholder="Area or postal code" autocomplete="postal-code"></label>
        <button class="btn btn-primary btn-lg" type="submit">{icon(I['search'])}<span>Find a coach</span></button>
      </form>
    </div>
    {COACH_CARD}
  </div>
</section>

<section class="section">
  <div class="container grid-3">
    <article class="card">
      <p class="eyebrow">About</p>
      <h2 class="h3" style="font-size:24px">Built for coaches who want to coach more and admin less.</h2>
      <a href="/about" class="more">About HiCoach {icon(I['arrow'])}</a>
    </article>
    <article class="card">
      <p class="eyebrow">Roadmap</p>
      <h2 class="h3" style="font-size:24px">What we're building next.</h2>
      <a href="/roadmap" class="more">See the roadmap {icon(I['arrow'])}</a>
    </article>
    <article class="card">
      <p class="eyebrow">Investors</p>
      <h2 class="h3" style="font-size:24px">Company facts and investor information.</h2>
      <a href="/investors" class="more">Investor relations {icon(I['arrow'])}</a>
    </article>
  </div>
</section>

<section class="cta-band section-tight" id="get-the-app">
  <div class="container inner">
    <div style="display:grid;gap:8px">
      <h2 class="h1">Coach more. Chase less.</h2>
      <p class="cta-sub">Get found. Get booked. Get paid.</p>
    </div>
    <div class="store-links">
      <a class="btn btn-ink btn-lg" href="{APP_STORE}">Download on the App Store</a>
      <a class="btn btn-ink btn-lg" href="{PLAY}">Get it on Google Play</a>
    </div>
  </div>
</section>"""
page('index.html', 'HiCoach · Run your coaching like a real business', 'HiCoach is the business tool for coaches in Singapore: get found, manage students and lessons, get paid without chasing, and plan around your own data.', '/', home)

# ---------------------------------------------------------------- About
def trait(name, text):
    return f'<article class="card"><h3 class="h3 accent">{name}</h3><p class="muted">{text}</p></article>'

about = f"""<section class="page-hero">
  <div class="container">
    <p class="eyebrow">About HiCoach</p>
    <h1 class="h1">Built for coaches who want to coach more and <span class="accent">admin less.</span></h1>
    <p class="lead">Most coaches are great at coaching and stuck doing everything else: chasing payments, juggling schedules in chats, guessing at the season ahead. HiCoach runs that side for them.</p>
  </div>
</section>
<section class="section" style="padding-top:0">
  <div class="container grid-3">
    <article class="card"><p class="eyebrow">What it is</p><h2 class="h3">A business tool for coaches</h2><p class="muted">Profile, students, lessons, payments, calendar sync, insights and a nightly brief, with a marketplace that puts coaches in front of new clients.</p></article>
    <article class="card"><p class="eyebrow">Who it serves</p><h2 class="h3">Independent coaches first</h2><p class="muted">Freelance coaches across sports, from solo pros to small teams. Students and parents book, pay and follow their lessons through it.</p></article>
    <article class="card"><p class="eyebrow">Brand promise</p><h2 class="h3">Coach more. Chase less.</h2><p class="muted">More clients, less admin, paid on time, and decisions backed by your own data.</p></article>
  </div>
</section>
<section class="section dark on-dark">
  <div class="container">
    <div class="section-head">
      <p class="eyebrow">How we work</p>
      <h2 class="h2">HiCoach turns a coaching side hustle into a <span class="accent">coaching business.</span></h2>
    </div>
    <div class="grid-3">
      {trait('Professional', 'Considered and premium, never cheap: a tool coaches are proud to run their business on.')}
      {trait('Smart', 'Data-led and proactive. It tells you what’s coming before you have to ask.')}
      {trait('Trustworthy', 'Honest about money and data. Coaches and parents always know where they stand.')}
      {trait('Verified', 'Credibility first. Every coach is real, checked and proven.')}
      {trait('Seamless', 'Effortless from booking to payment to payout. No chasing.')}
      {trait('Coach-first, student-friendly', 'Built around the coach’s business, welcoming for every student.')}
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
</section>"""
page('about.html', 'About · HiCoach', 'HiCoach is the business tool for independent coaches: more clients, less admin, paid on time.', '/about', about)

# ---------------------------------------------------------------- Roadmap
def theme(ic, title, text):
    return f'<article class="card theme"><div class="icon-tile">{icon(I[ic])}</div><span class="tag">Coming soon</span><h2 class="h3">{title}</h2><p class="muted">{text}</p></article>'
roadmap = f"""<section class="page-hero">
  <div class="container">
    <p class="eyebrow">Roadmap</p>
    <h1 class="h1">What we're building.</h1>
    <p class="lead">The next version of HiCoach, by theme. We don't publish dates; each theme ships when it's ready.</p>
  </div>
</section>
<section class="section" style="padding-top:0">
  <div class="container grid-3">
    {theme('bell', 'Instant lesson requests', 'A notification the moment a student requests a lesson, with Accept and Decline right there.')}
    {theme('moon', 'Nightly brief', 'Every evening at 8 pm, a brief of your lessons tomorrow.')}
    {theme('calendar', 'Calendar sync', 'Lessons go on your Google or Apple calendar; your own events block your availability.')}
    {theme('chart', 'Coach insights', 'Earnings, hours taught, cancellations and rain-outs month by month, and students who haven’t booked in a while.')}
    {theme('link', 'Payment links', 'A coach creates a lesson or package and shares a link; the student confirms and pays in one click.')}
    {theme('wallet', 'Payouts every Sunday', 'Earnings and weekly payouts to your account, in one place.')}
    {theme('layers', 'More sports', 'Coaches can teach more than tennis, each sport with its own rate and packages.')}
    {theme('globe', 'Book on the web', 'Students browse, book and pay at hicoach.app/explore, no app needed.')}
    {theme('users', 'Family accounts', 'Parents book and pay for their children from one account.')}
  </div>
</section>"""
page('roadmap.html', 'Roadmap · HiCoach', 'What HiCoach is building next: instant lesson requests, a nightly brief, calendar sync, coach insights, payment links and more.', '/roadmap', roadmap)

# ---------------------------------------------------------------- Investors
investors = f"""<section class="page-hero">
  <div class="container">
    <p class="eyebrow">Investor relations</p>
    <h1 class="h1">Interested in HiCoach?</h1>
    <p class="lead">HiCoach is a business tool for coaches: they get found by new students, manage students and lessons, get paid and plan around their own data. Students and parents book and pay through it.</p>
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
</section>"""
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
