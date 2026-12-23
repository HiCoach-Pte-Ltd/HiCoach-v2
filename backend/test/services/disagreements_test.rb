require "test_helper"

# Lisa and Daniel disagree about Chloe's lesson, Sat 12 Dec, 11:00 am to 12:00 pm (spec, "Weather
# reports, coach no-show and contests", Joshua, 10 and 11 Dec 2026).
class DisagreementsTest < ActiveSupport::TestCase
  AFTER = "2026-12-12 12:30".freeze

  def lesson = lessons(:chloe_today)
  def daniel = users(:daniel)
  def lisa = users(:lisa)
  def coach = coach_profiles(:daniel)

  def write(side, text, at: AFTER, on: lesson)
    travel_to(t(at)) { Disagreements::Write.new(on, user: side == "coach" ? daniel : lisa, side: side, text: text, now: t(at)).call }
  end

  def open?(side, at, on: lesson) = Disagreements.open?(on.reload, side: side, now: t(at))
  def told(kind) = Notification.where(kind: kind).map { [ _1.user, _1.data ] }
  def refusal(&) = assert_raises(Requests::Refused, &).code
  def page(side, at: AFTER) = Disagreements::Page.new(lesson.reload, side: side, viewer: side == "coach" ? daniel : lisa, now: t(at))

  def staff
    @staff ||= User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: [ "admin" ], password: "correct-horse").tap do |user|
      StaffMember.create!(email: user.email, user: user, approves_payouts: true)
    end
  end

  def decide(disagreement, decision: "The chat shows Daniel arrived at 11:05.", by: staff, at: "2026-12-13 10:00")
    Disagreements::Decide.new(disagreement, choice: "unchanged", decision: decision, by: by, now: t(at)).call
  end

  test "a lesson that went ahead can be disagreed about from its end for 48 hours, by either side" do
    %w[student coach].each do |side|
      assert_equal [ false, true, true, false ],
                   [ "2026-12-12 11:59", "2026-12-12 12:00", "2026-12-14 11:59", "2026-12-14 12:00" ].map { open?(side, _1) }
    end
  end

  test "not while a report still waits for the coach's answer" do
    NoShows::Report.new(lisa, lesson, now: t("2026-12-12 11:12")).call
    assert_not open?("student", AFTER)
    NoShows::Answer.new(lesson, agree: false, now: t("2026-12-12 12:40"), by: daniel).call
    assert open?("student", "2026-12-12 12:41")
  end

  test "not while Lisa's weather report waits either" do
    Weather::StudentReport.new(lisa, lesson, stopped_at: t("2026-12-12 11:20"), now: t("2026-12-12 11:25")).call
    assert_equal [ false, false ], %w[student coach].map { open?(_1, AFTER) }
    Weather::AnswerStudentReport.new(lesson, agree: false, now: t("2026-12-12 12:40"), by: daniel).call
    assert_equal [ true, true ], %w[student coach].map { open?(_1, "2026-12-12 12:41") }
  end

  test "Lisa can disagree with a charge Daniel's holiday for Chloe, or his weather cancellation, made" do
    StudentHolidays::Set.new(daniel, learners: [ lesson.learner ], starts_on: Date.new(2026, 12, 12), ends_on: Date.new(2026, 12, 12),
                                     now: t("2026-12-12 09:00"), coach: coach).call
    assert_equal [ "student_holiday", true ], lesson.reload.cancellation.then { [ _1.reason, _1.charged? ] }
    assert_equal [ true, false ], %w[student coach].map { open?(_1, "2026-12-12 09:05") }

    wet = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-12 15:00"), ends_at: t("2026-12-12 16:00"))
    Lessons::CancelByCoach.new(coach, wet, reason: "weather", scope: "this_lesson", now: t("2026-12-12 14:00")).call
    assert_equal [ "weather", true ], wet.reload.cancellation.then { [ _1.reason, _1.charged? ] }
    assert_equal [ true, false ], %w[student coach].map { open?(_1, "2026-12-12 14:05", on: wet) }
  end

  test "an unanswered no-show report: Daniel can disagree, Lisa got what she asked for" do
    NoShows::Report.new(lisa, lesson, now: t("2026-12-12 11:12")).call
    NoShows::AcceptUnanswered.new(now: t("2026-12-13 00:00")).call
    assert_equal [ true, false ], [ open?("coach", "2026-12-13 08:00"), open?("student", "2026-12-13 08:00") ]
  end

  test "a late cancellation Daniel made because Lisa asked: Lisa can disagree from then on" do
    Lessons::CancelByCoach.new(coach, lesson, reason: "student_asked", scope: "this_lesson", now: t("2026-12-12 09:00")).call
    assert lesson.reload.cancellation.charged?
    assert_equal [ true, false ], [ open?("student", "2026-12-12 09:05"), open?("coach", "2026-12-12 09:05") ]
    assert_not open?("student", "2026-12-14 12:00")
  end

  test "nobody disagrees with a cancellation of their own, or one that cost nothing" do
    Lessons::CancelByStudent.new(lisa, lesson, scope: "this_lesson", now: t("2026-12-12 09:00")).call
    assert_equal [ false, false ], %w[student coach].map { open?(_1, "2026-12-12 09:05") }
    other = lessons(:chloe_dec_19)
    Lessons::CancelByCoach.new(coach, other, reason: "other", scope: "this_lesson", now: t("2026-12-12 09:00")).call
    assert_equal [ false, false ], %w[student coach].map { open?(_1, "2026-12-12 09:05", on: other) }
    asked = lessons(:chloe_jan_2)
    Lessons::CancelByCoach.new(coach, asked, reason: "student_asked", scope: "this_lesson", now: t("2026-12-12 09:00")).call
    assert_equal [ "student", false ], asked.reload.cancellation.then { [ _1.reason, _1.charged? ] }
    assert_equal [ false, false ], %w[student coach].map { open?(_1, "2026-12-12 09:05", on: asked) }
  end

  test "Lisa disagrees, Daniel is told and answers once, and Lisa is told" do
    d = write("student", "  Daniel left at 11:30.  ")
    assert_equal [ "student", lisa, "Daniel left at 11:30.", t(AFTER) ], [ d.side, d.opened_by, d.reason, d.opened_at ]
    assert_equal [ [ daniel, { "by" => "Lisa Moh" } ] ], told("lesson_disagreed")
    assert_equal("cant_disagree", refusal { write("student", "And he was late.") })

    # The answer isn't held to the 48 hours: Lisa could have written in the last minute.
    write("coach", "We finished at 12.", at: "2026-12-15 09:00")
    assert_equal [ "We finished at 12.", daniel ], [ d.reload.reply, d.replied_by ]
    assert_equal [ [ lisa, { "by" => "Daniel Reyes" } ] ], told("lesson_disagreement_answered")
    assert_equal("cant_disagree", refusal { write("coach", "Really.") })
  end

  test "both of Chloe's parents hear what Daniel wrote and what HiCoach decided, and his own words aren't his to answer" do
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [])
    ParentLinks.accept(ParentLinks.create(lisa, lesson.learner, now: t("2026-12-12 08:45")), tom, now: t("2026-12-12 08:45"))
    d = write("coach", "Chloe came 30 minutes late.")
    assert_equal [ lisa, tom ].to_set, told("lesson_disagreed").to_set(&:first)
    assert_empty Coach::Requests.waiting_disagreements(coach)
    decide(d)
    assert_equal [ daniel, lisa, tom ].to_set, told("lesson_disagreement_decided").to_set(&:first)
  end

  test "nothing typed, or too much, is refused and changes nothing" do
    assert_equal("disagree_text", refusal { write("student", "  ") })
    assert_equal("disagree_text", refusal { write("student", "a" * 1001) })
    assert_equal 0, Disagreement.count
  end

  test "each side reads the same words with their own name for them" do
    write("student", "Daniel left at 11:30.")
    mine = page("student")
    assert_equal "Daniel is told and can send their side. Then HiCoach decides.", mine.line
    assert_equal [ [ "You wrote", "Daniel left at 11:30.", [] ] ], mine.messages.map(&:to_h).map(&:values)
    assert_not mine.writable?

    his = page("coach")
    assert_equal "Lisa disagrees about this lesson. Send your side, then HiCoach decides.", his.line
    assert_equal [ "Lisa wrote" ], his.messages.map(&:label)
    assert_equal [ true, "Send your side", "Your side" ], [ his.writable?, his.open_label, his.form_title ]
    assert_equal "Lisa sees what you write. HiCoach then decides with both sides, and you're both told.", his.form_lines.first

    write("coach", "We finished at 12.")
    assert_equal "HiCoach has both sides and decides next.", page("student").line
    assert_equal [ "Lisa wrote", "You wrote" ], page("coach").messages.map(&:label)
  end

  test "the form says until when, and who reads it" do
    lines = page("student").form_lines
    assert_includes lines.first, "Daniel sees what you write and can answer."
    assert_equal "You can send this once, until Mon 14 Dec, 12:00 pm.", lines.last
    assert_includes page("coach").form_lines.first, "Lisa sees what you write and can answer."
  end

  test "Daniel's pay waits until HiCoach decides, and the wallet says so" do
    CoachEarning.create!(coach_profile: coach, lesson: lesson, amount_cents: 7612, source: "lesson_charge", earned_at: t("2026-12-12 12:00"))
    later = t("2026-12-20 10:00")
    before = Coach::Wallet.available_cents(coach, later)
    d = write("student", "Daniel left at 11:30.")
    assert_equal before - 7612, Coach::Wallet.available_cents(coach, later)
    wallet = Coach::Wallet.new(coach, now: later).call
    assert_equal [ 7612, [], "S$76.12 waits until HiCoach decides about a lesson." ], wallet.values_at(:pending_cents, :pending, :disagreed_line)
    row = wallet[:earnings].find { _1[:title] == "Lesson with Chloe" && _1[:waiting_line] }
    assert_equal [ 7612, nil, "waits for HiCoach's decision" ], row.values_at(:amount_cents, :available_on, :waiting_line)
    assert_includes page("coach").line, "Your pay for it waits until then."
    assert_not_includes page("student").line, "pay"

    decide(d)
    assert_equal before, Coach::Wallet.available_cents(coach, later)
    assert_nil Coach::Wallet.new(coach, now: later).call[:disagreed_line]
    # The lesson's own 48 hours still count.
    just_before, then_on = [ "2026-12-14 11:59", "2026-12-14 12:00" ].map { Coach::Wallet.available_cents(coach, t(_1)) }
    assert_equal 7612, then_on - just_before
  end

  test "HiCoach decides: both are told, read why, and nothing more can be sent" do
    d = write("student", "Daniel left at 11:30.")
    decide(d)
    assert_equal [ "unchanged", staff, t("2026-12-13 10:00") ], [ d.reload.outcome, d.decided_by, d.decided_at ]
    assert_equal [ daniel, lisa ].sort_by(&:id), told("lesson_disagreement_decided").map(&:first).sort_by(&:id)
    assert_equal "HiCoach looked into it and the lesson stays as it is.", page("student").line
    assert_equal [ "HiCoach wrote", "The chat shows Daniel arrived at 11:05.", [] ], page("coach").messages.last.to_h.values
    assert_equal("cant_disagree", refusal { write("coach", "Thanks.", at: "2026-12-13 11:00") })
    assert_raises(Admin::Refused) { decide(d) }
  end

  test "only staff who approve payouts decide, and they must say why" do
    d = write("student", "Daniel left at 11:30.")
    assert_raises(Admin::Refused) { decide(d, decision: " ") }
    other = User.create!(email: "ann@hicoach.app", name: "Ann", roles: [ "admin" ], password: "correct-horse")
    StaffMember.create!(email: other.email, user: other)
    assert_raises(Admin::Refused) { decide(d, by: other) }
    assert_not d.reload.decided?
  end
end
