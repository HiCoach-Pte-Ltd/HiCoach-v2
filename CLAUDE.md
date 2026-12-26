# HiCoach v2

HiCoach is a Singapore tennis coaching marketplace: students find coaches, book lessons,
buy lesson packages (credits) and pay; coaches manage lessons, students and payouts.
This repo is v2, a full rebuild of the live app (v1 lives in the old `hicoach-app` and
`hicoach-mobile` repos, which are reference only and must not be copied wholesale).

## Current work

- Slice 7 (the student and parent app, A1 to A10 and links that open the app) is built; A5, the card and the
  bank's approval, merged as #437 on 17 Dec. Read `docs/handover/2026-12-17-slice-7-handover.md`: what was built,
  how it was checked, what only tests cover (nothing has run on a real phone), what waits on Joshua, and what
  later slices must carry.
- Slice 9 (calendars: Apple Calendar through the iPhone) is built, apart from the privacy policy's Apple Calendar
  section (pull request #395: Joshua decided on 16 Dec 2026 that Claude's review replaces the lawyer's, and he merges it). Read `docs/handover/2026-12-14-slice-9-handover.md`: what was
  built, how it was checked, what only tests cover, what waits on Joshua, and what later slices must carry.
- Slice 8 (notifications) is built and merged. Read `docs/handover/2026-12-13-slice-8-handover.md`: what was
  built, how it was checked, what only tests cover, what waits on Joshua before notices reach real phones,
  and what later slices must carry.
- Slice 2 (the four coach journeys) is built on `feature/slice-2-coach-journeys`. Read
  `docs/handover/2026-12-06-slice-2-handover.md` before continuing: what is done, how it was checked, the
  rulings, Joshua's open questions and what later slices must carry out. Slice 1 is merged; its hand-over
  is `docs/handover/2026-12-05-slice-1-handover.md`.

## Source of truth

- `docs/requirements.md` is the product and technical spec. Read the relevant section
  before building any feature.
- If something is not covered by `docs/requirements.md`, or the spec is ambiguous or
  contradicts itself, STOP and ask. Do not guess, and do not fill gaps with assumptions.
- Items marked "Recommended" in the spec are not decided yet; ask before building them
  as if they were.

## Repo layout

- `mobile/` – Flutter app for iOS and Android (students, parents, coaches). See `mobile/CLAUDE.md`.
- `backend/` – Ruby on Rails app: the API the mobile app calls, the student web app
  (Hotwire pages at hicoach.app/explore: browse, book, pay, payment links) and the admin panel.
  See `backend/CLAUDE.md`.
- `website/` – the hicoach.app website (static, Firebase Hosting). See `website/README.md`.
- `docs/` – `requirements.md` (product spec) and `brand.md` (colours, fonts, logo, components, copy rules).
- `.claude/skills/` – the anti-slop design rules every screen and page is checked against (see "Design work"), and the development skills for building, reviewing and shipping changes (see "Development skills"). Sources are in `.claude/skills/README.md`.
- `SETUP.md` – how the projects were generated and what a machine needs to run them.
- `codemagic.yaml` – iOS and Android release builds on Codemagic, run from `mobile/` (setup steps are in its header).
- `.github/workflows/` – automatic checks on every pull request (`backend.yml`, `mobile.yml`, `website.yml`, `design.yml`); the Cloud Run deploy is still to be added. `.github/dependabot.yml` opens weekly library-update pull requests.

## Rules that apply everywhere

- All times are Singapore time (Asia/Singapore). All money is SGD.
- Store money as integer cents, never floats.
- The business rules (fees, credits, holds, charges, cancellations, refunds, payouts)
  live in the backend only (`backend/app/services/`). The mobile app and the web app
  display results from the API; they never recalculate money or credit rules themselves.
- Payments are Airwallex. There is no Stripe in v2.
- Every change comes with tests. Do not mark work done until the tests pass.
- One feature per branch. Keep changes small enough to review in one sitting.
- Never commit secrets: keystores (.jks, .keystore), key.properties, .env files,
  API keys, service-account JSON, Rails master keys, Apple .p8/.p12 files,
  google-services.json or GoogleService-Info.plist. Ask the user where a secret
  should be stored instead (Codemagic environment variables, Google Secret Manager).
- Every screen and page follows `docs/brand.md`: use its tokens (never hex in widgets or
  views), primary buttons are Ink text on Emerald 500, and a booked hour is always a
  "lesson" in UI copy (coach, student, lesson, package, booking).
- App identity must match the live store listings exactly (case-sensitive):
  Android applicationId `com.app.hiCoach`, iOS bundle ID `com.app.hiCoach`.

## Design work (Joshua, 9 Dec 2026)

Any task that builds, changes or reviews a screen or page (the coach app, the student and parent
pages, the admin panel, the website) follows the anti-slop rules in `.claude/skills/`. Backend-only
and test-only work does not.

- Read `.claude/skills/antislop/SKILL.md` first, then `antislop-ui`, `antislop-human` and
  `antislop-layoutmobile` as the work needs. Where they come from and what was left out is in
  `.claude/skills/README.md`.
- `docs/brand.md` is the design direction (the skill calls this file `DESIGN.md`). The skill is a
  filter on top of it and never replaces it. Where the two collide, stop and ask Joshua, then
  record his answer in `docs/brand.md` under "Design rules".
- When to use it is decided: both ways. Do not ask the skill's "during or after" question. New and
  changed screens follow the rules as they are built. Screens that already exist are audited one
  area at a time: a numbered list of findings goes to Joshua, and only the numbers he picks are
  fixed. The one exception is the build loop (below): it fixes findings that plainly break
  `docs/brand.md` or the antislop rules without asking, and still sends matters of taste to Joshua.
- The skill's PASS/FAIL report goes in the pull request description. To Joshua, say in plain words
  what was checked, what failed and what was fixed. If a page could not be run on the machine, say
  "not run" (rule R-35); never claim a click-through that did not happen.
- For Flutter screens, the web-only rules (pointer cursor, HTML landmarks) mean their Flutter
  equivalents: Semantics labels, 44 to 48px tap targets, visible focus, text scaling and the
  reduce-motion setting.
- Edit views, CSS and widgets in the source files, not with scripts that replace strings (R-33).
- Never run the skill's installer (`npx antislop-ai`) or any script from its source repo. The
  copies here are text only.

## Development skills (Joshua, 9 Dec 2026)

Joshua asked for these skills to be used while building the app. They live in `.claude/skills/`;
where they come from is in `.claude/skills/README.md`. The rules in this file win where a skill
says otherwise: every change still comes with tests, `docs/requirements.md` gaps still go to
Joshua, and pull requests are never merged by Claude, except by the build loop (below) or when
Joshua asks for a merge in chat.

- Coding work (backend, mobile, website): follow `ponytail` at the full level: the smallest change
  that fully solves the task, using what the repo already has. A deliberate limit gets a
  `shortcut: <the limit>, <when to upgrade>` comment. End the reply with what was skipped and any risk.
- While building, apply the `principle-*` skills where they fit: `principle-fix-root-causes` when
  debugging, `principle-test-behavior-not-implementation` when writing tests,
  `principle-boundary-discipline` for validation and API input, `principle-model-the-domain` for
  stateful rules (lesson, booking, credit and payout states), and `principle-prove-it-works` before
  calling anything done.
- Five skills from ECC (Joshua, 26 Dec 2026) are reference for the tools the app is built with:
  `rails-patterns` and `rails-security` for backend work, `dart-flutter-patterns` when writing the app,
  `flutter-dart-code-review` when reviewing it, and `postgres-patterns` for tables, indexes and slow
  queries. Where one differs from this file, `backend/CLAUDE.md`, `mobile/CLAUDE.md`, the spec or the
  way the code already does it, the project wins. No gem, package or new folder is added because a
  skill shows one. The differences already found are in `.claude/skills/README.md`.
- Before changing an unfamiliar area, use `how` (how it works) and `why` (why it was built that
  way). For a risky change, money or credits above all, run `blast-radius` before opening the
  pull request.
- Before opening a pull request: `deslop` on the branch, `ponytail-review` on the diff, then
  `make-pr-easy-to-review` for the description. Write pull request text, docs and hand-overs
  through `unslop`.
- On an open pull request: `fix-ci` for failing checks, `fix-merge-conflicts` for conflicts,
  `get-pr-comments` for review comments. `verify-this` when a fix needs proof that it worked.
- Only when Joshua asks: `ponytail-audit` (a whole folder or the repo), `ponytail-debt`,
  `thermo-nuclear-review`, `bro`.

## The build loop (Joshua, 20 Dec 2026)

Joshua runs a self-paced build loop (`/loop`) to finish a polished student and parent app, coach app
and admin panel on iOS, Android and the web, and the v1 data copy. Its rules:

- Each piece gets its own `claude/<topic>` branch from the latest `main` and its own pull request.
- The loop merges the pull requests it opened itself (squash, with the head commit) once every check
  is green, the pull request can merge cleanly and no review asks for changes. It merges no other
  pull request and never force-pushes.
- It fixes design findings that plainly break `docs/brand.md` or the antislop rules without asking
  first. Findings that are a matter of taste go to Joshua as a numbered list.
- It may settle small UI details the spec doesn't fix (wording, empty states, spacing, order on a
  screen). Each is marked "Recommended: Claude's choice, <date>" in `docs/requirements.md` and listed in
  the pull request.
- It never guesses about money, credits, fees, refunds, payouts, legal text or privacy, or about
  anything that needs Joshua's keys or accounts. That question goes under "Questions for Joshua" in
  `docs/roadmap.md`, Joshua is told in chat, and the loop moves on.
- It never touches v1 or its repos, commits secrets, deploys or starts Codemagic builds.
- Every decision it makes also goes in `docs/decisions-to-check.md`, the money ones first (Joshua, 22 Dec 2026:
  "Whatever decisions you make, just compile them into a list and I will look through them at my own timing").
  A pull request that makes a decision adds it there, or the next docs pull request does.
