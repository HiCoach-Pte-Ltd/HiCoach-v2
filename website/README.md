# hicoach.app website

Static site served by Firebase Hosting. GoDaddy holds the domain; its DNS points to Firebase.

- `public/index.html` – the home page, written by hand on the taste-skill kit (`public/assets/kit`,
  MIT licence, github.com/Leonxlnx/taste-skill). It also holds the header and footer every page uses.
- `public/assets/css/hicoach.css` – the brand layer over the kit (docs/brand.md wins where they differ);
  `pages.css` – inner pages only. Fonts are self-hosted in `public/assets/fonts`.
- `build.py` – writes the inner pages (about, roadmap, investors, support, privacy, terms, get, 404),
  copying the header and footer out of `index.html`. After editing either, run
  `python3 website/build.py` and commit both.
- App screens – the home page is built around the app's screens: `public/assets/screens/<slot>.webp`,
  listed in `screens.json` (where each came from, its alt text). The pages only name slots, so
  replacing a screen is one command and no HTML change:
  `python3 website/tools/screens.py add coach-requests new.png --source "iOS build 2.0"`.
  Any height works: a tall screen scrolls inside the phone frame. Today they are cut from the
  HiCoach Screen Specs mockup (Dec 2026). `python3 website/tools/screens.py list` shows every slot.
- Scroll sections (`assets/js/screens-scroll.js`, `assets/css/screens.css`): three phone tours (the
  coach app, payment links, booking from chat) each pin a phone; each screen pauses briefly, scrolls inside the phone, then the next slides up over it. The
  student reel carries a row of phones sideways. The script sets each section's height from the
  measured screens, so a short screen takes little scroll and a tall one more.
  Built from Meng To's scroll-scrubbed-visual-sequence skill (github.com/mengto/skills): native
  scroll is the only source of truth, drawn straight each frame with no easing or timed transitions,
  and reduced motion shows plain content.
- Drawn screens: the payment-link and chat tours show screens the mockup has no image for (the link
  in a message, the web confirm page, the booking card). They are HTML (`<div class="drawn">` in
  `index.html`, styled under "drawn screens" in `screens.css`) and scale with the phone. To swap one
  for a real screenshot, add it with `tools/screens.py add` and replace the div with its `<img>`.
- `/get` – where every "Get the app" button lands: a phone goes straight to its store, a desktop
  sees both store links.
- `test_site.py` – checks the pages (run `python3 -m unittest website/test_site.py`); GitHub runs
  it on every pull request (`.github/workflows/website.yml`).
- `test_scroll.py` – opens the home page in Chromium at desktop and phone sizes and scrolls through
  both sections: the phone must never sit still for more than a quarter of a screen of scrolling,
  and must follow the scroll at once. Needs `pip install playwright` and
  `playwright install chromium`; it skips itself without them. GitHub runs it too.
- `firebase.json` – Hosting settings. `/explore` and `/explore/**` go to the Rails app on
  Cloud Run (service `hicoach-backend`, region `asia-southeast1`; create the service with that
  name, or change it here). Everything else is served from `public/`.
- Brand rules (colours, fonts, logo, copy): `docs/brand.md`. Never use a hex value in a page;
  use the tokens in `hicoach.css`.
- Design checks: the home page passed the taste-skill finish gate (`gate.mjs`, run from this folder;
  its working files go in `.taste-skill/`, which git and Firebase ignore).

Still to add before going live:
- Legal review of `privacy.html` and `terms.html` (both show a "Draft for legal review" banner).
- `/.well-known/assetlinks.json` (Android app links: needs the app signing key's SHA-256 from
  Play Console) and `/.well-known/apple-app-site-association` (iOS: needs the Apple Team ID).
- Real screenshots or photographs of coaches at work, if wanted: the page shows the app as live HTML mock-ups
  (sample names and numbers), and has no photographs.

Deploy (once a Firebase project exists): `firebase deploy --only hosting` from this folder.
