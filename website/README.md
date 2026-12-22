# hicoach.app website

Static site served by Firebase Hosting. GoDaddy holds the domain; its DNS points to Firebase.

- `public/index.html` – the home page, written by hand on the taste-skill kit (`public/assets/kit`,
  MIT licence, github.com/Leonxlnx/taste-skill). It also holds the header and footer every page uses.
- `public/assets/css/hicoach.css` – the brand layer over the kit (docs/brand.md wins where they differ);
  `pages.css` – inner pages only. Fonts are self-hosted in `public/assets/fonts`.
- `build.py` – writes the inner pages (about, roadmap, investors, support, privacy, terms, get, sign-in, 404),
  copying the header and footer out of `index.html`. After editing either, run
  `python3 website/build.py` and commit both.
  It also tags every `/assets/` link on every page with `?v=` and the file's content hash, so a release
  never pairs a new page with an hour-old cached stylesheet or script. After changing any file in
  `assets/` (a stylesheet, a script, a screen), run it again; `test_site.py` fails until you do.
- `firebase.json` – pages are always checked for a fresh copy (`*.html`, and clean addresses such as `/`
  and `/about` through the `^/[^.]*$` rule); `/assets/` files are kept for an hour.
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
- Header menus (`assets/js/nav.js`): on a computer a menu opens on hover; clicking a link in it
  closes it, and it opens again once the pointer leaves. `test_nav.py` checks this in Chromium.
- `/get` – where every "Get the app" button lands: a phone goes straight to its store, a desktop
  sees both store links.
- `public/share.jpg` – the picture in a shared link's preview: the home page at 1200 x 630. It has the fee on it, so take
  it again when the home page's first screen or the fee changes.
- `public/robots.txt` and `public/sitemap.xml` – for search engines. `build.py` writes the sitemap from the pages it makes.
- `test_site.py` – checks the pages (run `python3 -m unittest website/test_site.py`); GitHub runs
  it on every pull request (`.github/workflows/website.yml`).
- `test_scroll.py` – opens the home page in Chromium at desktop and phone sizes and scrolls through
  both sections: the phone must never sit still for more than a quarter of a screen of scrolling,
  and must follow the scroll at once. Needs `pip install playwright` and
  `playwright install chromium`; it skips itself without them. GitHub runs it too.
- `firebase.json` – Hosting settings: everything is served from `public/`. `/explore` is not routed
  yet (see "When the backend is on Cloud Run" below).
- Brand rules (colours, fonts, logo, copy): `docs/brand.md`. Never use a hex value in a page;
  use the tokens in `hicoach.css`.
- Design checks: the home page passed the taste-skill finish gate (`gate.mjs`, run from this folder;
  its working files go in `.taste-skill/`, which git and Firebase ignore).

Still to add before going live:
- `/.well-known/assetlinks.json` (Android app links: needs the app signing key's SHA-256 from
  Play Console) and `/.well-known/apple-app-site-association` (iOS: needs the Apple Team ID).
- Real screenshots or photographs of coaches at work, if wanted: the page shows the app as live HTML mock-ups
  (sample names and numbers), and has no photographs.

Deploy (once a Firebase project exists): `firebase deploy --only hosting` from this folder.

## Deploying

The site is on Firebase Hosting in the `hicoach-app` project (`.firebaserc`). The `deploy` job in
`.github/workflows/website.yml` runs after the tests pass:

- a pull request is deployed to a preview channel, `pr-<number>`, kept for 7 days; the link is in the run's summary
- a push to `main` goes live

### When the backend is on Cloud Run

`/explore` (the student web app) is the Rails backend. Firebase checks every Cloud Run rewrite when it
publishes, and fails if the Cloud Run API is off or the service doesn't exist, so the rewrites go back into
`firebase.json` only once the service `hicoach-backend` runs in `asia-southeast1`:

```json
"rewrites": [
  { "source": "/explore", "run": { "serviceId": "hicoach-backend", "region": "asia-southeast1" } },
  { "source": "/explore/**", "run": { "serviceId": "hicoach-backend", "region": "asia-southeast1" } },
  { "source": "/home", "run": { "serviceId": "hicoach-backend", "region": "asia-southeast1" } },
  { "source": "/home/**", "run": { "serviceId": "hicoach-backend", "region": "asia-southeast1" } }
]
```

"Sign in" in the header opens `/sign-in`, a page with the two ways in: coaches go to coach.hicoach.app, students
and parents to the student pages' sign-in. Its menu on a computer holds the same two links. The website does not
serve `/home` yet, so until the backend is live the student link is the test site's `/home`, at its full address
(`STUDENT_SIGN_IN` in `build.py`, and once by hand in the header in `public/index.html`; `test_site.py` checks the
two agree and that no page links to `/home`). When `/home` is routed, change both to `/home`. The sign-in
buttons on `/home` post to `/auth/...`, and the student pages use other addresses too (`/l/`, `/p/`, `/g/`,
`/chat/`, `/account/`, `/lessons`, `/messages`): each needs its rewrite as well; `backend/config/routes.rb` lists
them under `module: :web`.

Firebase Hosting then passes only one cookie, named `__session`, through to Cloud Run, and gives up on a
request after 60 seconds.

### One-time setup: let GitHub deploy without a stored key

GitHub signs in to Google Cloud with Workload Identity Federation: each run gets a short-lived token that only
this repository can use, so no service-account key exists to leak. A project owner runs this once in
Cloud Shell (console.cloud.google.com, the terminal icon), with the `hicoach-app` project selected:

```sh
PROJECT=hicoach-app
REPO=HiCoach-Pte-Ltd/HiCoach-v2
SA=github-website-deploy@$PROJECT.iam.gserviceaccount.com
NUM=$(gcloud projects describe $PROJECT --format='value(projectNumber)')

gcloud services enable iamcredentials.googleapis.com sts.googleapis.com firebasehosting.googleapis.com --project=$PROJECT

# the account the deploy runs as, with the roles Firebase's own GitHub setup grants
gcloud iam service-accounts create github-website-deploy --project=$PROJECT --display-name="GitHub: website deploy"
for role in roles/firebasehosting.admin roles/firebaseauth.admin roles/run.viewer roles/serviceusage.apiKeysViewer; do
  gcloud projects add-iam-policy-binding $PROJECT --member="serviceAccount:$SA" --role=$role --condition=None
done

# trust GitHub's tokens, but only from this repository
gcloud iam workload-identity-pools create github --project=$PROJECT --location=global --display-name="GitHub Actions"
gcloud iam workload-identity-pools providers create-oidc hicoach-v2 --project=$PROJECT --location=global \
  --workload-identity-pool=github --display-name="HiCoach-v2 repository" \
  --issuer-uri="https://token.actions.githubusercontent.com" \
  --attribute-mapping="google.subject=assertion.sub,attribute.repository=assertion.repository" \
  --attribute-condition="assertion.repository == '$REPO'"
gcloud iam service-accounts add-iam-policy-binding $SA --project=$PROJECT --role=roles/iam.workloadIdentityUser \
  --member="principalSet://iam.googleapis.com/projects/$NUM/locations/global/workloadIdentityPools/github/attribute.repository/$REPO"

# the two values GitHub needs
echo "GCP_WORKLOAD_IDENTITY_PROVIDER = projects/$NUM/locations/global/workloadIdentityPools/github/providers/hicoach-v2"
echo "GCP_DEPLOY_SERVICE_ACCOUNT = $SA"
```

Then add the two printed values in GitHub as repository **variables** (not secrets; neither is secret):
Settings → Secrets and variables → Actions → Variables. Until both are set, the deploy job is skipped.

### The hicoach.app domain

Add `hicoach.app` (and `www.hicoach.app`, redirecting to it) as custom domains of the Hosting site in the
Firebase console. Firebase shows the DNS records to add at GoDaddy, then issues the certificate itself.

