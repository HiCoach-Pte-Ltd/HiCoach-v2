# One student's page Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Tapping a student on the Students tab opens their page: the top card, the coach's private note, lessons coming up and lesson history, 20 at a time.

**Architecture:** Three endpoints under `/api/v1/coach/students/:learner_id` built from small services: the top card reuses `Coach::StudentsOverview`'s row so the two never disagree, coming-up lessons reuse `Coach::LessonCard.for_list`, history rows come from a new `Coach::StudentHistory`, and the note lives in a new `student_notes` table. The app adds a `StudentScreen` at `/students/:learnerId`.

**Tech Stack:** Rails 8 + minitest (backend, runs in GitHub Actions only); Flutter 3.50.1 + Riverpod + go_router (mobile).

**Spec:** `docs/superpowers/specs/2026-12-10-student-page-design.md`

## Global Constraints

- Figures and outcome words come from the backend; the app never works out money. The app formats times only, with `SgFormat`, as other screens do.
- Top card figures must equal the student's row in `GET /api/v1/coach/students/overview` (same code).
- The note: at most 2,000 characters; per (coach_profile, learner); only the coach who wrote it ever receives it. Saving blank text deletes it.
- Placeholder copy: "Add a note about Chloe. Only you see it." Footer: "Saved Thu 10 Dec · only you see this". Empty coming up: "Nothing booked". Empty history: "No lessons yet".
- History: 20 a page, newest first (`starts_at desc, id desc`); statuses `completed`, `cancelled`, `declined`.
- Outcome words: "S$76.28 earned", "Taught", "S$76.28 late cancel", "Rained off", "Cancelled by Lisa", "Cancelled by you", "Cancelled", "Declined".
- A learner who is not one of the coach's `CoachStudent`s: 404 `not_found` on all three endpoints.
- Design: `docs/brand.md` tokens only, Material Symbols Rounded, sentence case, anti-slop rules (root `CLAUDE.md`, "Design work"); amber chips use the brand tokens, not raw hex.
- Two pull requests against `main`, never stacked: server (Tasks 1 to 3, with the design and this plan), then the screen (Tasks 4 and 5) on a new branch from `main` once the first is merged.

## Review Focus

1. A lesson with a chargeback: its history figure drops by the chargeback; at S$0 or below the row shows words with no amount. Test in Task 2.
2. A late cancellation the coach waived: the coach keeps the money, so the row still says "S$… late cancel". Test in Task 2.
3. Another coach's note for the same learner never shows, and a coach can't save a note for someone else's student. Test in Task 3.
4. A parent who has two children: each child's page shows only that child's lessons and note. Test in Task 3.
5. Saving the note while offline or with a server error keeps the typed text and shows the error; Save stays on. Test in Task 5.

---

### Task 1: The note table and the top card for one student

**Files:**
- Create: `backend/db/migrate/20261210000000_create_student_notes.rb`, `backend/app/models/student_note.rb`
- Modify: `backend/db/schema.rb`, `backend/app/services/coach/students_overview.rb`, `backend/app/models/coach_profile.rb` (`has_many :student_notes, dependent: :destroy`)
- Test: `backend/test/models/student_note_test.rb`, `backend/test/services/coach/students_overview_test.rb`

**Interfaces:**
- Produces: `StudentNote` (uuid id, `coach_profile_id`, `learner_id`, `body` text not null, timestamps; unique index on `[coach_profile_id, learner_id]`; `validates :body, presence: true, length: { maximum: 2000 }`).
- Produces: `Coach::StudentsOverview#row_for(learner_id) -> Hash | nil` — the same hash as one entry of `call[:students]`, nil when the learner is not the coach's student. `call` keeps its output unchanged.

- [ ] **Step 1: Failing tests** — `StudentNote` rejects a blank body and 2,001 characters, and a second note for the same coach and learner; `row_for(learners(:chloe).id)` equals the Chloe entry of `call[:students]`; `row_for` of another coach's learner is nil.
- [ ] **Step 2: Push the branch and read Backend checks** — Expected: those tests FAIL (no table, no method).
- [ ] **Step 3: Migration, model, and `row_for`** — `row_for` reads only that learner's `coach_students`; share the earnings/taught/payer/sport lookups with `call` rather than copying them.
- [ ] **Step 4: Backend checks** — Expected: PASS, the whole suite green.
- [ ] **Step 5: Commit** `Add student notes and one student's top card`

### Task 2: `Coach::StudentHistory`

**Files:**
- Create: `backend/app/services/coach/student_history.rb`
- Test: `backend/test/services/coach/student_history_test.rb`

**Interfaces:**
- Produces: `Coach::StudentHistory.new(coach_profile, learner_id, page: 1).call -> { lessons: [row], next_page: Integer | nil }`, `PER_PAGE = 20`. Each row: `{ id:, starts_at:, ends_at:, location_name:, outcome: String }` (ISO 8601 Singapore times as `LessonCard.iso`).
- Outcome, in this order: `declined` → "Declined"; `completed` → earned > 0 ? "#{Copy.money(earned)} earned" : "Taught"; `cancelled` with `cancellation.late?` and earned > 0 → "#{Copy.money(earned)} late cancel"; reason `weather` → "Rained off"; reason `student` or `student_holiday` → "Cancelled by #{Copy.first_name(cancelled_by&.name || payer.name)}"; reason `coach` or `coach_holiday` → "Cancelled by you"; else "Cancelled". `earned` is the sum of the lesson's `CoachEarning`s (chargebacks included), read for the whole page in one query.

- [ ] **Step 1: Failing tests** — one per outcome above, with fixture lessons for Chloe; a chargeback taking a lesson to 0 gives "Taught"; a waived late cancel still says "S$… late cancel"; 21 lessons give 20 rows and `next_page: 2`, page 2 gives 1 row and `next_page: nil`; newest first; another learner's lessons (Chloe's brother, same payer) never appear; open lessons never appear.
- [ ] **Step 2: Backend checks** — Expected: FAIL (`uninitialized constant Coach::StudentHistory`).
- [ ] **Step 3: Implement** with `includes(:cancellation, :payer, cancellation: :cancelled_by)` and one `CoachEarning.where(lesson_id:).group(:lesson_id).sum(:amount_cents)`.
- [ ] **Step 4: Backend checks** — Expected: PASS.
- [ ] **Step 5: Commit** `Add a student's lesson history`

### Task 3: The three endpoints, documented

**Files:**
- Create: `backend/app/services/coach/student_page.rb`, `backend/app/controllers/api/v1/coach/student_notes_controller.rb`, `docs/api/examples/coach_student.json`
- Modify: `backend/config/routes.rb`, `backend/app/controllers/api/v1/coach/students_controller.rb`, `docs/api/README.md`
- Test: `backend/test/integration/api/v1/coach/student_page_test.rb`

**Interfaces:**
- Consumes: `StudentsOverview#row_for`, `StudentHistory`, `StudentNote`.
- Produces: `GET /api/v1/coach/students/:id` → `{ student: <row_for hash>, packages_on_offer: bool, note: { text:, saved_on: "Thu 10 Dec" } | null, coming_up: [LessonCard], history: { lessons:, next_page: } }`. Coming up: the learner's lessons in `Lesson::OPEN_STATUSES` with `starts_at >= now`, `order(:starts_at, :id)`, through `LessonCard.for_list`.
- Produces: `GET /api/v1/coach/students/:id/history?page=` → `StudentHistory#call`.
- Produces: `PUT /api/v1/coach/students/:id/note {text}` → `{ note: {text, saved_on} | null }`; blank deletes; over 2,000 characters → 422 `note_too_long` "Keep the note under 2,000 characters.".
- Routes: `resources :students, only: %i[index show]` with `get :history, on: :member` and `resource :note, only: :update, controller: "student_notes"`; `format: false` as the others.

- [ ] **Step 1: Failing integration tests** — the page for Chloe has her row equal to her overview row, her open lessons only, and the first history page; the note round-trips through PUT then GET; blank PUT gives `note: null`; 2,001 characters gives 422; another coach's GET, history and PUT for Chloe give 404 and don't see or change Daniel's note; a learner id that doesn't exist gives 404; without a token 401.
- [ ] **Step 2: Backend checks** — Expected: FAIL (no route).
- [ ] **Step 3: Implement** the service, controllers and routes; write the README section and the example (Chloe, with a note, one coming-up lesson, four history rows matching the spec's sketch); an example test like the overview one compares the example's keys to a real response.
- [ ] **Step 4: Backend checks** — Expected: PASS.
- [ ] **Step 5: Commit, push, open PR 1** against `main`; Joshua merges.

### Task 4: The app's student page model and controller (new branch from `main`)

**Files:**
- Create: `mobile/lib/features/students/student_page_models.dart`, `mobile/lib/features/students/student_page_controller.dart`
- Test: `mobile/test/features/students/student_page_models_test.dart`

**Interfaces:**
- Consumes: `StudentRow.fromJson` (existing, `students_models.dart`), `LessonCard.fromJson` (`core/models/lesson_card.dart`).
- Produces: `StudentPage { StudentRow student; bool packagesOnOffer; StudentNote? note; List<LessonCard> comingUp; List<HistoryRow> history; int? nextPage }`, `StudentNote { String text; String savedOn }`, `HistoryRow { String id; DateTime startsAt, endsAt; String? locationName; String outcome }`.
- Produces: `studentPageProvider` — `AsyncNotifierProvider.autoDispose.family<StudentPageController, StudentPage, String>` (learner id) with `Future<void> showMore()` (appends the next page, keeps the rest) and `Future<void> saveNote(String text)` (PUT, then replaces `note`; throws `ApiException` on failure so the screen can show it).

- [ ] **Step 1: Failing tests** — parse `docs/api/examples/coach_student.json` (via `readExample('coach_student')`), check each field; null note and empty lists parse.
- [ ] **Step 2: Run** `flutter test test/features/students/student_page_models_test.dart` — Expected: FAIL (no file).
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** — Expected: PASS.
- [ ] **Step 5: Commit** `Add the student page model`

### Task 5: The student page screen

**Files:**
- Create: `mobile/lib/features/students/student_screen.dart`
- Modify: `mobile/lib/features/students/students_screen.dart` (card tap), `mobile/lib/app/router.dart` (`Routes.student(String learnerId) => '/students/$learnerId'`, route builds `StudentScreen(learnerId:)`)
- Test: `mobile/test/features/students/student_screen_test.dart`, `mobile/test/features/students/students_screen_test.dart`

**Interfaces:**
- Consumes: `studentPageProvider`, `HcLessonCard`, the Students tab's card pieces (`_Figure`, `_Credit`, `_Action` — move them to `mobile/lib/features/students/student_card_parts.dart` so both screens use them).

- [ ] **Step 1: Failing widget tests** — tapping Chloe's card on Students opens her page and Back returns to Students; the page shows the figures, credit line, note text and footer, coming-up card, four history rows with their outcome words and Show more; Show more adds page 2's rows; Save is off until the text changes, saves, and the footer updates; a failing save keeps the text, shows the error, Save stays on; a new student shows "No lessons yet" and the empty-note placeholder; "Nothing booked" with no coming-up lessons; tapping a history row opens `/lessons/:id`; a screen reader can press Save and Show more; at 320 px with 1.3× text and real fonts nothing overflows.
- [ ] **Step 2: Run** `flutter test test/features/students` — Expected: FAIL.
- [ ] **Step 3: Implement** to the approved preview: top section on a paper card, "YOUR NOTE" / "COMING UP" / "HISTORY" section labels (`HcSectionLabel`), history rows as `HcListRow`-style rows with day and time on the left and the outcome on the right; computer width capped like Students (504 px, top-left).
- [ ] **Step 4: Run** `flutter test` and `flutter analyze` — Expected: all pass, no issues.
- [ ] **Step 5: Commit, push, open PR 2** against `main`; Joshua merges.
