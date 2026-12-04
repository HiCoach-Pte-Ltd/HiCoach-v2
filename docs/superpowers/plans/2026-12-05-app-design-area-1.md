# App design, area 1 (coach core) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A filled HiCoach design system and the area 1 (coach core) screens and four clickable journeys on the Design canvas, approved by Joshua and ready for Claude Code to build in Flutter.

**Architecture:** The design sources live in the repo under `design/` (version-controlled, checked by tests) and are published to the two existing artifacts: `design/system/project/` → the Design System artifact, `design/canvas/project/` → the Design canvas. Tokens are copied exactly from `docs/brand.md` (which `mobile/lib/app/theme/` already matches); artboards style themselves only through the design system's `tokens.css` and `components/bundle.css`.

**Tech Stack:** Design System and Design (canvas) artifact types (their formats: `artifact-type/reference/format.md` on each artifact); HTML/CSS artboards (`.dc.html`); Python 3 `unittest` checks; the website's woff2 fonts and photos.

**Spec:** `docs/superpowers/specs/2026-12-04-app-design-design.md` (approved 5 Dec 2026), with `docs/brand.md` and `docs/requirements.md`.

## Global Constraints

- Design System artifact: https://claude.ai/artifact/Wt7V7WFQELdyeddMNE7CZ2, title "HiCoach". Design canvas: https://claude.ai/artifact/Y3sxKFgBNy7ApATXUyVBPU, title "HiCoach app", area 1 on page id `coach-core` named "1 · Coach core".
- Colours: exactly the 21 tokens of brand.md "Colour tokens" plus `greyOnDark` #A9B6AF and `danger` #B5443F (both already in the Flutter theme). No other colour. No gradients, glows or neon.
- Type: Sora 600–800 for titles and numbers, Plus Jakarta Sans 400–600 for body; the nine styles of brand.md "App scale" with their exact size, line height, weight and tracking.
- Shape: radiusSm 10, radiusMd 14, radiusLg 20, radiusPill 100; spacing 4, 8, 12, 16, 20, 24, 32, 40; 20px screen margins; tap targets ≥ 44px; shadowCard `0 14px 30px -20px rgba(0,0,0,.25)` on raised cards only.
- Components as brand.md "Core components": primary button Emerald 500 fill with Ink text 18px semibold, radius 13px, padding 14px; pressed Emerald 600; disabled Paper2 fill with Grey text.
- Emerald text on light is Emerald 700, never 500. Never signal state by colour alone (status chips carry a word, and an icon where useful).
- Icons: Lucide-style line icons, 1.8px stroke, rounded caps, 24px grid, inline SVG; never emoji.
- Copy: sentence case, no exclamation marks; a booked hour is always a "lesson" (never "session" or "class"); one name each: coach, student, lesson, package, booking; prices "S$80", times Singapore time ("9:00 am").
- Content: tennis only; Singapore places; people from the website (coach Daniel Reyes; students Marcus Tan, Alex Tan, Lisa Moh, James Wu, Priya Lim, James Wong, Sarah Koh, Ravi Nair) with their photos from `website/public/assets/` (faces cropped as on the site).
- Phone artboards 390 × 844; screens taller than one phone are drawn at full content height (`h` grows) and say so in their title.
- Screens show outcomes the backend returns (amounts, charges, penalties); no screen explains a calculation the app would make itself.

## Review Focus

1. A long student name with a child ("Alexander Tan-Wijaya (for Isabelle)") on a lesson card: it must wrap or truncate cleanly, never collide with the time or status. Pinned by the `lesson-card` preview's long-name variant (Task 2).
2. A brand-new coach with nothing booked: no S$0.00 anywhere; every empty section shows its next step. Pinned by the `Home-new-coach` artboard and the zero-money check (Task 4).
3. A payment link for a "New student" who hasn't opened it yet: the lesson shows "Waiting for confirmation" with no name, not a blank. Pinned by the `Link-waiting-new-student` artboard (Task 6).
4. Series versus one-off lessons must be told apart without colour: the series mark is an icon plus "Every Sat". Pinned by the status-without-colour check (Task 2).
5. Larger system text (accessibility sizes): cards grow rather than clip. Pinned by the `lesson-card` preview at 130% text (Task 2).

---

### Task 1: Design system foundations (tokens, fonts, brand book)

**Files:**
- Create: `design/system/project/tokens.json`, `design/system/project/README.md`, `design/system/project/fonts/` (the six woff2 files copied from `website/public/assets/fonts/`)
- Create: `design/system/project/design-system.json` (index: `"v":3`, `"layout":"files"`, `title` "HiCoach", `namespace` "HiCoach", `libraries` `[]`, `createdOnFiles` now)
- Test: `design/test_design.py`

**Interfaces:**
- Produces: token names exactly as brand.md (`emerald50` … `goldSoft`, `greyOnDark`, `danger`), type styles `display title1 title2 price body bodyStrong label caption eyebrow`, spacing `space-4 … space-40`, radii `radius-sm radius-md radius-lg radius-pill`. The page generates `tokens.css` with CSS variables named after them; later tasks use only those variables.

- [ ] **Step 1: Write the failing tests** in `design/test_design.py`:
  - `test_colours_match_brand`: parse the hex table under "Colour tokens" in `docs/brand.md`; every row's token is in `tokens.json` `color.tokens` with the same hex (case-insensitive); `greyOnDark` = #A9B6AF and `danger` = #B5443F; no other colour token exists.
  - `test_type_scale_matches_brand`: the nine styles exist with brand.md's size / line height / weight (display 34/40/700 … eyebrow 12/16/600).
  - `test_readme_is_a_brand_book`: README has sections "Voice and copy", "Colour", "Type", "Shape and spacing", "Icons", "Components", and names "lesson" as the only word for a booked hour.
- [ ] **Step 2: Run** `python3 -m unittest design.test_design -v` → FAIL (files missing).
- [ ] **Step 3: Write** `tokens.json` (shape per the type's `format.md`: every family a list of `{name, value, usage}`; one theme "light"), the README brand book from brand.md, the index, and copy the fonts.
- [ ] **Step 4: Run** the tests → PASS.
- [ ] **Step 5: Publish** to the Design System artifact (`root` `design/system`, `file_path` …`/project/tokens.json`, `files` README and fonts; the index in the last call). Commit: `design: HiCoach design system foundations`.

### Task 2: Design system components

**Files:**
- Create: `design/system/project/components/bundle.css`; for each component `<C>`: `components/<C>/README.md` and `components/<C>/preview.html`
- Components: `Button` (primary, secondary, Book pill; states default, pressed, disabled, loading), `StatusChip` (Requested, Confirmed, Waiting for confirmation, Reschedule requested, Cancelled, Completed; each a word plus icon), `SeriesMark` (repeat icon + "Every Sat"), `LessonCard`, `ListRow`, `EmptyStateCard` (next-step card, never a zero), `ProgressSteps` ("2 of 6 done"), `SegmentedControl`, `BottomSheet`, `TextField`, `PickerRow` (date, time, student), `Avatar` (photo or initials), `VerifiedBadge`, `CoachCard`, `TabBar` (coach: Home, Schedule, Students, Messages, Wallet), `MilestoneRow`
- Modify: `design/test_design.py`

**Interfaces:**
- Consumes: Task 1 token variables.
- Produces: CSS classes `hc-btn hc-btn--primary|--secondary|--pill`, `hc-chip hc-chip--<status>`, `hc-series`, `hc-lesson-card` (slots `__time __who __place __note __status`), `hc-row`, `hc-empty`, `hc-steps`, `hc-seg`, `hc-sheet`, `hc-field`, `hc-picker`, `hc-avatar`, `hc-verified`, `hc-coach-card`, `hc-tabbar`, `hc-milestone`. Artboards use these classes.

- [ ] **Step 1: Write the failing tests:** `test_every_component_has_readme_and_preview`; `test_components_use_tokens_only` (no `#hex`, `rgb(` or named colour in `bundle.css` or previews except inside `var(...)` fallbacks: none allowed); `test_status_never_by_colour_alone` (each `hc-chip--*` preview contains visible text); `test_lesson_card_long_name_and_large_text` (`LessonCard/preview.html` contains the long-name variant "Alexander Tan-Wijaya (for Isabelle)" and a variant at 130% text); `test_copy_rules` (no "session", "class", "!" in any README or preview text).
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Write** `bundle.css` and each component's README (first sentence = summary; when to use; states) and preview, from brand.md "Core components" and the Global Constraints.
- [ ] **Step 4: Run** → PASS.
- [ ] **Step 5: Publish** the component files, then the cover (`components/Cover/preview.html`, per the type's `cover.md`) and the index last. Commit: `design: HiCoach components`.

### Task 3: Canvas set-up, first run and invite screens (spec 1.1, 1.8)

**Files:**
- Create: `design/canvas/project/canvas.json` (title "HiCoach app", page `coach-core`, `designSystems` record for the HiCoach system installed at `project/ds/hicoach/`), artboards `Main.dc.html` (area 1 overview: the ten parts and the four journeys, as a page), `SignIn.dc.html`, `Setup-path.dc.html` ("2 of 6 done"), `Setup-hours.dc.html`, `Invite-choose.dc.html` (booking page / lesson / package), `Invite-students.dc.html` (contacts and typed numbers, one tap per student), `Invite-share.dc.html` (WhatsApp share with the ready message)
- Create: `design/test_canvas.py`

**Interfaces:**
- Consumes: Task 2 classes; the installed `project/ds/hicoach/tokens.json`.
- Produces: artboard file names (later tasks link to them as journey steps).

- [ ] **Step 1: Write the failing tests** in `design/test_canvas.py`: `test_every_board_has_its_file` (each `boards` key exists and is in `order`); `test_artboards_use_design_system_only` (no hex or `rgb(` in any `.dc.html`); `test_copy_rules` (as Task 2, over artboard text); `test_required_boards` with the list for this task (later tasks extend it).
- [ ] **Step 2: Run** `python3 -m unittest design.test_canvas -v` → FAIL.
- [ ] **Step 3: Write** `canvas.json` and the artboards; the ready WhatsApp message reads: "Hi {first name}, I've moved my bookings to HiCoach. Book your next lesson with me here: {link}".
- [ ] **Step 4: Run** → PASS.
- [ ] **Step 5: Publish** (index and `Main.dc.html` first, then one artboard per call, per the Design type). Commit: `design: area 1 first run and invites`.

### Task 4: Home (spec 1.2)

**Files:** `design/canvas/project/Home.dc.html` (v1 coach with history: Today, Money coming in, On your way), `Home-new-coach.dc.html` (setup card, empty states, milestones); modify `canvas.json`, `design/test_canvas.py`

- [ ] **Step 1: Write the failing tests:** extend `test_required_boards`; `test_new_coach_never_sees_zero_money` (`Home-new-coach.dc.html` contains no "S$0" and contains "Invite"); `test_home_order` (in `Home.dc.html` "Today" appears before "Money coming in" before "On your way").
- [ ] **Step 2: Run** → FAIL. **Step 3: Write** both artboards. **Step 4: Run** → PASS.
- [ ] **Step 5: Publish and commit:** `design: area 1 home`.

### Task 5: Schedule, lesson details and requests (spec 1.3, 1.4, 1.5)

**Files:** `Schedule-week.dc.html` (4 weeks visible, series marks, holiday shading, calendar busy times shown blocked; filters Requests, Upcoming, Completed, Cancelled), `Schedule-day.dc.html`, `Requests.dc.html` (booking and reschedule requests; series accepted once), `Lesson-details.dc.html` (title, three notes, place and court, price and payment from the backend, actions), `Series-edit-sheet.dc.html` ("This lesson only" / "This and all later lessons"), `Cancel-reason-sheet.dc.html` (weather, the student asked, other; outcome shown before confirming), `Late-cancel-waive.dc.html` (a lesson the student cancelled inside the window, with "Waive late cancellation" and its result shown before confirming); modify `canvas.json`, tests

- [ ] **Step 1: Write the failing tests:** extend `test_required_boards`; `test_note_on_card` (`Schedule-day.dc.html` shows a private note line on a lesson card); `test_series_choice_wording` (the sheet holds both choices verbatim).
- [ ] **Step 2: Run** → FAIL. **Step 3: Write** the artboards. **Step 4: Run** → PASS.
- [ ] **Step 5: Publish and commit:** `design: area 1 schedule, lesson details, requests`.

### Task 6: Reschedule and send a lesson as a link (spec 1.6, 1.7)

**Files:** `Reschedule-pick.dc.html`, `Reschedule-sent.dc.html` (lesson shows "Reschedule requested"; original time stands), `New-lesson.dc.html` (student search / New student / for a child; date, time, repeat; place; court; title; notes; price before sending), `Link-share.dc.html`, `Link-waiting.dc.html` ("Waiting for Mrs Lim to confirm"), `Link-waiting-new-student.dc.html` ("New student · Waiting for confirmation"), `Link-confirmed.dc.html` (confirmed, in Google Calendar); modify `canvas.json`, tests

- [ ] **Step 1: Write the failing tests:** extend `test_required_boards`; `test_new_student_never_blank` (`Link-waiting-new-student.dc.html` contains "New student" and "Waiting for confirmation").
- [ ] **Step 2: Run** → FAIL. **Step 3: Write** the artboards. **Step 4: Run** → PASS.
- [ ] **Step 5: Publish and commit:** `design: area 1 reschedule and lesson links`.

### Task 7: Holidays and Google Calendar (spec 1.9, 1.10)

**Files:** `Holiday-dates.dc.html`, `Holiday-review.dc.html` (every lesson in the range, all to be cancelled, no per-lesson choice; students who will be told; lessons within 24 hours marked with the outcome the backend returns), `Holiday-done.dc.html` (series resume on {date}), `Calendar-connect.dc.html`; modify `canvas.json`, tests

- [ ] **Step 1: Write the failing tests:** extend `test_required_boards`; `test_holiday_review_names_students_and_resume` (contains "will be told" and "resume").
- [ ] **Step 2: Run** → FAIL. **Step 3: Write** the artboards (no "Keep this lesson" control anywhere). **Step 4: Run** → PASS.
- [ ] **Step 5: Publish and commit:** `design: area 1 holidays and calendar`.

### Task 8: The four clickable journeys and the hand-over

**Files:** modify the artboards to add prototype links (per the Design type's `format.md`); `canvas.json` `notes` titling each journey row; `design/test_canvas.py`; `design/README.md` (what is where, how to publish, how Claude Code reads it)

- [ ] **Step 1: Write the failing test** `test_journeys_link_through`: journey 1 SignIn → Setup-path → Invite-choose → Invite-students → Invite-share; journey 2 New-lesson → Link-share → Link-waiting → Link-confirmed; journey 3 Lesson-details → Series-edit-sheet → Reschedule-pick → Reschedule-sent; journey 4 Holiday-dates → Holiday-review → Holiday-done. Each step links to the next.
- [ ] **Step 2: Run** → FAIL. **Step 3: Add** the links and the journey titles. **Step 4: Run** all of `design/` tests → PASS.
- [ ] **Step 5: Publish**, open the canvas for Joshua, and list the calls made; commit `design: area 1 journeys`. Push the branch and open a pull request.
