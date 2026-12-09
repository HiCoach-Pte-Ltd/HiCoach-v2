# The coach's Students tab Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the Students tab's "coming in a later update" screen with the list of the coach's students, one row per child, with lessons taught, money earned, last lesson, credit left and three buttons.

**Architecture:** A new endpoint, `GET /api/v1/coach/students/overview`, built by a new service `Coach::StudentsOverview` that works out every figure (spec: the app never works out money). It shares the "which student does package money belong to" rule with Home's `Coach::HomeStudents` through a small extracted `Coach::StudentEarnings`. The Flutter app shows the rows, filters them by name on the phone, and opens Chat, New lesson and Send a package with the student already chosen.

**Tech Stack:** Rails 8 (backend, minitest), Flutter 3.50.1 with Riverpod and go_router (coach app).

**Spec:** `docs/superpowers/specs/2026-12-09-students-tab-design.md` (approved by Joshua, 9 Dec 2026), and `docs/requirements.md`.

## Global Constraints

- Figures come from the backend; the app never works them out (spec, "Earnings dashboard").
- Credit is shown in hours and minutes, never decimals: use `Credits.line` and `Copy.duration`.
- Credit line wording for the coach: "Lisa has 3 h of tennis credit left, expires 30 Nov 2027" (`Credits.line(..., owner:)`).
- One row per learner (child or adult), even with two paying parents.
- Buttons: one row of three equal buttons, icon above a word: "Message", "New lesson", "Package". Screen readers: "Message Lisa", "New lesson for Chloe", "Send Lisa a package".
- No phone number or email anywhere on the list.
- Design: `docs/brand.md` tokens only, Material Symbols Rounded icons (`Symbols.chat_bubble_rounded`, `Symbols.add_rounded`, `Symbols.send_rounded`, `Symbols.confirmation_number_rounded`), labels in sentence case, anti-slop rules (root `CLAUDE.md`, "Design work").
- Two pull requests against `main`, never stacked: the server first (Tasks 1 to 3, with the design and this plan); the screen (Tasks 4 to 6) on a new branch from `main` once the first is merged.

## Review Focus

1. A child with two paying parents: one row, lessons and earnings of both added, credit lines for each parent with credit, Message to the parent of the latest lesson. Test in Task 2.
2. A student whose every lesson was cancelled or declined: "No lessons yet", no last lesson, and no next lesson unless one is open. Test in Task 2.
3. A chargeback on a student's lesson lowers "earned"; a total at or below S$0 shows no "earned" figure rather than a negative one. Test in Task 2.
4. Credit that expired, or a batch with nothing left, shows no line. Test in Task 2.
5. Another coach's students, lessons or earnings never show. Test in Task 3.

---

### Task 1: Share Home's earnings-per-student rule

Home's `top_students` already decides whose package money is whose. The overview needs the same answer over all time, so the rule moves to one place.

**Files:**
- Create: `backend/app/services/coach/student_earnings.rb`
- Modify: `backend/app/services/coach/home_students.rb` (`top_students`, `package_totals` move out)
- Test: `backend/test/services/coach/student_earnings_test.rb`; `backend/test/services/coach/home_students_test.rb` must still pass unchanged

**Interfaces:**
- Produces: `Coach::StudentEarnings.new(coach_profile).by_learner(earned_at: nil) -> Hash{learner_id => Integer cents}`. `earned_at` is a range or nil (all time). Lesson earnings count for the lesson's learner (every source with a `lesson_id`, chargebacks included); package money with no lesson counts for `package_link.learner_id`, else the payer's first `CoachStudent`, else nobody.

- [ ] **Step 1: Write the failing tests**: `test "lesson money counts for the lesson's learner, all time"` (two earnings in different months for Chloe's lessons → one total); `test "a range keeps only that month"`; `test "upfront package money counts for the student the link was for"`; `test "a chargeback takes its amount off"` (earning of -8000 with a lesson → total lower by 8000).
- [ ] **Step 2: Run** `bin/rails test test/services/coach/student_earnings_test.rb` (in CI: the "Backend checks" job, since this PC can't run Rails). Expected: FAIL, uninitialized constant.
- [ ] **Step 3: Implement** `Coach::StudentEarnings#by_learner` by moving `HomeStudents#package_totals` and the lesson sum into it; `HomeStudents#top_students` calls `StudentEarnings.new(@coach).by_learner(earned_at: month)`.
- [ ] **Step 4: Run** the new test and `test/services/coach/home_students_test.rb`. Expected: PASS.
- [ ] **Step 5: Commit** "Coach: earnings per student in one place, for Home and Students".

### Task 2: `Coach::StudentsOverview`

**Files:**
- Create: `backend/app/services/coach/students_overview.rb`
- Test: `backend/test/services/coach/students_overview_test.rb`

**Interfaces:**
- Consumes: `Coach::StudentEarnings#by_learner`, `Credits.balance(payer_id:, coach_profile_id:, sport_id:, now:)`, `Credits.line(balance, sport_name:, now:, owner:)`, `Copy.learner_age`, `Copy.first_name`, `Copy.money(cents)` ("S$1,120").
- Produces: `Coach::StudentsOverview.new(coach_profile, now: Time.current).call -> Hash`:

```json
{
  "count_line": "7 students",
  "packages_on_offer": true,
  "students": [
    {
      "learner_id": "…", "payer_id": "…",
      "name": "Chloe", "learner_age": "9 this year", "payer_line": "Lisa Moh pays",
      "payer_first_name": "Lisa",
      "lessons_taught": 14, "earned_cents": 112000, "earned": "S$1,120",
      "last_lesson_on": "2026-12-08", "last_lesson": "Tue 8 Dec",
      "next_lesson": null,
      "credit": [ { "line": "Lisa has 3 h of tennis credit left, expires 30 Nov 2027", "package_used": 0.7 } ]
    }
  ]
}
```

Rules, each pinned by a test:
- Who: every learner in `coach.coach_students`, grouped by `learner_id`. `payer_line` is "<payer name> pays" when the learner isn't the payer's own learner (`learner.user_id != payer_id`), else null. With two payers: "Lisa Moh and Tom Moh pay".
- `payer_id` (where Message and Package go): the payer of the learner's latest lesson with the coach (any status), else the latest-joined `CoachStudent`.
- `lessons_taught`: count of `Lesson` with this coach, this learner, status `completed`.
- `earned_cents`: `StudentEarnings#by_learner` all time; `earned` is the formatted amount, null when `earned_cents <= 0`.
- `last_lesson`: the latest completed lesson's start date, "Tue 8 Dec" (year added when not this year, as `Credits.expiry_day`); null with none.
- `next_lesson`: only when `lessons_taught` is 0: the earliest open lesson (`Lesson::OPEN_STATUSES`, starting after now), "Sat 12 Dec, 9:00 am"; else null.
- `credit`: for each payer of the learner, for each sport the coach teaches, `Credits.line(..., owner: payer first name)` when not nil. `package_used`: when the soonest-expiring open batch came from a package, `taken_minutes / minutes` rounded to 2 places; else null.
- Order: learners with `lessons_taught` 0 first, latest `joined_on` first; then latest `last_lesson_on` first; ties by name.
- `count_line`: "1 student" / "N students".
- `packages_on_offer`: the coach has at least one active package.

- [ ] **Step 1: Write the failing tests** (fixtures: `coach_profiles(:daniel)`, `users(:lisa)`, `learners(:chloe)`, travel to `t("2026-12-12 08:45")`; make `CoachStudent` rows as `chat_cards_test.rb` does):
  - `test "one row per child, named with who pays"`: Chloe's row has `payer_line` "Lisa Moh pays", `learner_age` "9 this year".
  - `test "counts only taught lessons and their last date"`: 2 completed + 1 cancelled → `lessons_taught` 2, `last_lesson` the later completed one.
  - `test "a student with nothing taught shows the next lesson"`: one confirmed future lesson, one cancelled past → `lessons_taught` 0, `next_lesson` "Sat 19 Dec, 10:00 am", `last_lesson` nil.
  - `test "a child with two paying parents is one row"` (Review Focus 1): second payer books a lesson for Chloe → one row, lessons and earned add up, `payer_id` the latest lesson's payer, `payer_line` names both.
  - `test "a chargeback lowers earned, and nothing positive shows no figure"` (Review Focus 3).
  - `test "credit lines name the payer, and expired or used credit shows none"` (Review Focus 4): an open batch → line "Lisa has 3 h of tennis credit left, expires 30 Nov 2027"; an expired batch → `credit` empty.
  - `test "package_used is the share of the package booked or used"`: a 10-hour package batch with 7 h taken → 0.7.
  - `test "order: nothing taught first, then the latest lesson"`.
- [ ] **Step 2: Run** `bin/rails test test/services/coach/students_overview_test.rb`. Expected: FAIL.
- [ ] **Step 3: Implement** `Coach::StudentsOverview#call` with the rules above. Load lessons for the coach's learners in one grouped query (count and max per learner), not one query per row.
- [ ] **Step 4: Run** the test. Expected: PASS. Run `bundle exec rubocop app/services/coach test/services/coach` (runs on this PC). Expected: no offenses.
- [ ] **Step 5: Commit** "Coach: the students overview, worked out on the server".

### Task 3: `GET /api/v1/coach/students/overview`, documented

**Files:**
- Modify: `backend/config/routes.rb` (`resources :students` gets `get :overview, on: :collection`)
- Modify: `backend/app/controllers/api/v1/coach/students_controller.rb` (add `overview`)
- Create: `docs/api/examples/coach_students_overview.json` (the sample Saturday, as `coach_home.json` is)
- Modify: `docs/api/README.md` (a `### GET /api/v1/coach/students/overview` section after `GET /api/v1/coach/students`)
- Test: `backend/test/integration/api/v1/coach/students_overview_test.rb`

**Interfaces:**
- Consumes: `Coach::StudentsOverview`.
- Produces: the JSON of Task 2 at `GET /api/v1/coach/students/overview`, and the example file the app's tests read (Task 4).

- [ ] **Step 1: Write the failing tests**: `test "matches docs/api/examples/coach_students_overview.json"` (`assert_matches_example`, as `home_test.rb`); `test "the example is exactly what the sample Saturday returns"`; `test "another coach's students never show"` (Review Focus 5: a `CoachStudent` and earnings of another coach → not in Daniel's list); `test "a student is refused without a coach login"` (401/403 as other coach endpoints).
- [ ] **Step 2: Run** `bin/rails test test/integration/api/v1/coach/students_overview_test.rb`. Expected: FAIL (no route).
- [ ] **Step 3: Implement** the route and `def overview; render json: ::Coach::StudentsOverview.new(coach_profile).call; end`; write the example from the sample Saturday's answer; write the README section.
- [ ] **Step 4: Run** the test, then push the branch and open the pull request "Students tab, piece 1: the server list" against `main` (body ends with the Claude Code line). Expected: "Backend checks" pass (`gh pr checks <n> --watch`).
- [ ] **Step 5: Commit** before pushing: "API: GET /api/v1/coach/students/overview".

### Task 4: The app's students models and controller

Starts on a new branch from `main` after piece 1 is merged.

**Files:**
- Create: `mobile/lib/features/students/students_models.dart`, `mobile/lib/features/students/students_controller.dart`
- Test: `mobile/test/features/students/students_models_test.dart`

**Interfaces:**
- Produces: `StudentsOverview.fromJson(Map<String, dynamic>)` with `countLine`, `packagesOnOffer`, `students` (`List<StudentRow>`); `StudentRow` with the fields of Task 2 in camelCase and `List<StudentCredit> credit` (`line`, `double? packageUsed`); `StudentRow.matches(String query) -> bool` (case-insensitive on `name` and `payerLine`); `studentsOverviewProvider` (`AsyncNotifierProvider.autoDispose`, GET `/api/v1/coach/students/overview`, as `packagesProvider`).

- [ ] **Step 1: Write the failing test**: `test('reads the API example', ...)` parses `readExample('coach_students_overview')` and checks Chloe's row fields; `test('matches by the student or who pays', ...)`: "lisa" matches Chloe, "zzz" matches nobody.
- [ ] **Step 2: Run** `flutter test test/features/students/students_models_test.dart` (Flutter at `C:\Users\josht\sdk\flutter-3.50.1\flutter\bin`). Expected: FAIL.
- [ ] **Step 3: Implement** the models and provider.
- [ ] **Step 4: Run** the test. Expected: PASS.
- [ ] **Step 5: Commit** "Students: the overview's models".

### Task 5: New lesson opened with a student chosen

**Files:**
- Modify: `mobile/lib/app/router.dart` (`Routes.lessonLinkFor(String learnerId, String payerId)` → `'$lessonLink?learner=…&payer=…'`; the lesson-link route passes them on)
- Modify: `mobile/lib/features/links/new_lesson_screen.dart` (`NewLessonScreen` gains `learnerId`, `payerId`; when both are given the student picker starts on that pair, found with `GET /api/v1/coach/students?payer_id=`, the way the chat's lesson form picks its student)
- Test: the existing New lesson test file under `mobile/test/features/links/`

**Interfaces:**
- Produces: `Routes.lessonLinkFor(learnerId, payerId)`.

- [ ] **Step 1: Write the failing test**: `testWidgets('opened for a student, New lesson starts with them', ...)`: open with Chloe's pair → the student field shows "Lisa Moh · Parent of Chloe" as the picker does.
- [ ] **Step 2: Run** it. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the New lesson tests. Expected: all PASS.
- [ ] **Step 5: Commit** "New lesson: open with a student already chosen".

### Task 6: The Students screen

**Files:**
- Create: `mobile/lib/features/students/students_screen.dart`
- Modify: `mobile/lib/app/router.dart` (the `/students` route shows `StudentsScreen` in place of `ComingLaterScreen`)
- Test: `mobile/test/features/students/students_screen_test.dart`

**Interfaces:**
- Consumes: `studentsOverviewProvider`, `openChat(api, personId:)` and `Routes.chat`, `Routes.lessonLinkFor`, `Routes.packageSendTo`, `Routes.settingsPackages`, `Routes.invite`, `HcPackageProgress`'s bar look (6 px, `paper2` track, `emerald500` fill, `radiusSm`), `HcTabBar` with tab index 2, the side menu on wide windows as other tabs.

Layout (the approved preview, `docs/superpowers/specs/2026-12-09-students-tab-design.md`): title "Students" (`title1`), the count line, a search box ("Search by name", Grey edge), then a Paper card per row: avatar, name, the age and payer line; three figures in Sora (`price` style) with captions "lessons", "earned", "last lesson", or the "No lessons yet · Next lesson …" line; one credit block per line (bar when `packageUsed` is set, ticket icon, the line); then the three equal buttons. No match: "No student called “…”." Empty list: "Your students show here once they book or confirm a lesson." with New lesson and Invite students.

- [ ] **Step 1: Write the failing tests** (fake API with the example):
  - `testWidgets('shows each student with their figures')`: "Chloe", "Lisa Moh pays", "14", "S$1,120", "Tue 8 Dec", the credit line.
  - `testWidgets('a student with nothing taught shows the next lesson')`.
  - `testWidgets('search keeps the matching students')`: type "lisa" → Chloe shown, Marcus not; "zzz" → the no-match line.
  - `testWidgets('Message opens the chat with whoever pays')`: POST `/api/v1/coach/conversations` with Lisa's `person_id`, then the chat route.
  - `testWidgets('New lesson and Package open with the student chosen')`, and `Package` with `packagesOnOffer` false opens Packages.
  - `testWidgets('the three buttons are equal and say the whole action to screen readers')`: same widths; semantics labels "Message Lisa", "New lesson for Chloe", "Send Lisa a package".
  - `testWidgets('no students yet')`.
- [ ] **Step 2: Run** `flutter test test/features/students/`. Expected: FAIL.
- [ ] **Step 3: Implement** `StudentsScreen` (a `ConsumerStatefulWidget` holding the search text).
- [ ] **Step 4: Run** `flutter test`, `flutter analyze` and `dart format --set-exit-if-changed .` from `mobile/` with Flutter 3.50.1. Expected: all pass. Look at it in a browser at phone and computer widths against the preview.
- [ ] **Step 5: Commit**, push and open "Students tab, piece 2: the screen" against `main`. Expected: "Mobile checks" pass.
