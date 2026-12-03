# hicoach.app website

Static site served by Firebase Hosting. GoDaddy holds the domain; its DNS points to Firebase.

- `public/` – what is served: the pages, `assets/css/site.css`, self-hosted fonts and the logo.
- `build.py` – writes the pages in `public/` (shared header and footer in one place).
  Edit it, then run `python3 website/build.py` and commit both.
- `test_site.py` – checks the pages (run `python3 -m unittest website/test_site.py`); GitHub runs
  it on every pull request (`.github/workflows/website.yml`).
- `firebase.json` – Hosting settings. `/explore` and `/explore/**` go to the Rails app on
  Cloud Run (service `hicoach-backend`, region `asia-southeast1`; create the service with that
  name, or change it here). Everything else is served from `public/`.
- Brand rules (colours, fonts, logo, copy): `docs/brand.md`. Never use a hex value in a page;
  use the tokens in `site.css`.

Still to add before going live:
- Legal review of `privacy.html` and `terms.html` (both show a "Draft for legal review" banner).
- `/.well-known/assetlinks.json` (Android app links: needs the app signing key's SHA-256 from
  Play Console) and `/.well-known/apple-app-site-association` (iOS: needs the Apple Team ID).
- Real coach data on the home page once `/explore` is live (the coach card is labelled illustrative).

Deploy (once a Firebase project exists): `firebase deploy --only hosting` from this folder.
