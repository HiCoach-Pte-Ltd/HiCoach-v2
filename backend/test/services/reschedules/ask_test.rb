require "test_helper"

module Reschedules
  # A student asks to move a lesson, and can take the request back (spec, "Rescheduling" and
  # "Student side, 8 Dec 2026"). Sat 12 Dec 2026 8:45 am: Lisa pays for Chloe's Sat 19 Dec 11:00 am
  # lesson with Daniel, whose Sun 13 Dec 7:00 am and 9:00 am and Wed 16 Dec 7:00 am are free.
  class AskTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)
    def lesson = lessons(:chloe_dec_19)

    def ask(*times, by: :lisa, note: nil, at: now, on: lesson, **change)
      Ask.new(users(by), on, times: times, note: note, now: at, **change).call
    end

    def refusal(*times, **options) = assert_raises(::Requests::Refused) { ask(*times, **options) }

    test "one time: a waiting request for the coach, with the note, and the lesson stays" do
      r = ask(t("2026-12-13 09:00"), note: "  School  concert on the 19th ")
      assert_equal [ lesson, users(:lisa), "this_lesson", "waiting" ], [ r.lesson, r.requested_by, r.scope, r.status ]
      assert_equal [ t("2026-12-13 09:00"), t("2026-12-13 10:00"), "School concert on the 19th" ], [ r.new_starts_at, r.new_ends_at, r.student_note_for_coach ]
      assert_not r.several_times?
      assert_equal t("2026-12-19 11:00"), lesson.reload.starts_at
      assert_includes Coach::Requests.waiting_reschedules(coach), r
      n = Notification.find_by!(kind: "reschedule_requested")
      assert_equal [ users(:daniel), lesson ], [ n.user, n.lesson ]
      assert_equal({ "starts_at" => "2026-12-13T09:00:00+08:00", "ends_at" => "2026-12-13T10:00:00+08:00", "note" => "School concert on the 19th" }, n.data)
    end

    test "several times: the coach picks one, and the lesson moves there" do
      r = ask(t("2026-12-16 07:00"), t("2026-12-13 09:00"))
      assert_equal [ t("2026-12-13 09:00"), t("2026-12-16 07:00") ], r.times.map(&:starts_at)
      assert_equal 2, Notification.find_by!(kind: "reschedule_requested").data["times"].size
      Answer.new(r, by: users(:daniel), accept: true, starts_at: t("2026-12-16 07:00"), now: now).call
      assert_equal t("2026-12-16 07:00"), lesson.reload.starts_at
    end

    test "the coach's limit on how many times, and a coach who takes no requests" do
      coach.update!(reschedule_times_limit: 1)
      r = refusal(t("2026-12-13 09:00"), t("2026-12-16 07:00"))
      assert_equal [ "too_many_times", "Offer one new time." ], [ r.code, r.message ]
      coach.update!(reschedule_times_limit: 0)
      lesson.reload # the lesson read its coach's settings for the first refusal
      r = refusal(t("2026-12-13 09:00"))
      assert_equal [ "no_reschedules", "Daniel doesn't take requests to move a lesson. Message Daniel, or cancel the lesson." ], [ r.code, r.message ]
      assert_not Ask.open?(lesson, now: now)
      assert_equal 0, RescheduleRequest.where(lesson: lesson).count
    end

    test "the same request sent twice is one request, and the coach is told once" do
      first = ask(t("2026-12-13 09:00"))
      assert_equal first, ask(t("2026-12-13 09:00"), at: now + 1.minute)
      assert_equal [ 1, 1 ], [ lesson.reschedule_requests.count, Notification.where(kind: "reschedule_requested", lesson: lesson).count ]
    end

    test "a new time must be one of the coach's free times, not sooner than the coach's minimum notice" do
      assert_equal "slot_not_offered", refusal.code
      assert_equal "slot_not_offered", refusal(t("2026-12-13 09:00"), t("2026-12-13 09:00")).code
      assert_equal "slot_not_offered", refusal(t("2026-12-13 08:00")).code # Priya's lesson
      assert_equal "slot_not_offered", refusal(t("2026-12-25 09:00")).code # Daniel's holiday
      assert_equal "slot_not_offered", refusal(t("2026-12-13 09:00"), nil).code
      coach.update!(minimum_notice_hours: 24)
      assert_equal "slot_not_offered", refusal(t("2026-12-13 07:00")).code
      assert ask(t("2026-12-13 09:00")).persisted?
    end

    # Spec, "The length of a booked lesson, 11 Dec 2026": the lesson keeps its own length.
    test "a student can move a lesson to a start on the half hour; the coach's own picker keeps the hour" do
      assert_equal "slot_not_offered", refusal(t("2026-12-16 07:15")).code
      r = ask(t("2026-12-16 07:30"))
      assert_equal [ t("2026-12-16 07:30"), t("2026-12-16 08:30") ], [ r.new_starts_at, r.new_ends_at ]
      assert_not Coach::RescheduleOptions.offered?(coach, lesson, t("2026-12-16 07:30"), now: now)
      assert Coach::RescheduleOptions.offered?(coach, lesson, t("2026-12-16 07:00"), now: now)
    end

    test "refused while a request waits, for a lesson that isn't booked or has started, and for a long note" do
      assert_equal "reason_needed", refusal(t("2026-12-13 09:00"), note: "a" * 301).code
      ask(t("2026-12-13 09:00"))
      assert_not Ask.open?(lesson, now: now)
      assert_equal "reschedule_waiting", refusal(t("2026-12-16 07:00")).code
      assert_equal "not_reschedulable", refusal(t("2026-12-16 07:00"), by: :priya, on: lessons(:priya_request)).code
      assert_equal "not_reschedulable", refusal(t("2026-12-20 09:00"), on: lessons(:chloe_today), at: t("2026-12-12 11:00")).code
      assert_raises(ArgumentError) { ask(t("2026-12-16 07:00"), by: :alex) }
    end

    test "this and all later lessons: a series change the coach accepts, leaving out a week that is taken" do
      create_confirmed(learner: :alex, starts_at: t("2027-01-03 09:00"), ends_at: t("2027-01-03 10:00"))
      r = ask(t("2026-12-20 09:00"), scope: "all_later")
      assert_equal [ "all_later", nil, t("2026-12-20 09:00"), t("2026-12-20 10:00") ], [ r.scope, r.until_on, r.new_starts_at, r.new_ends_at ]
      assert_includes r.reschedule_request_weeks.map { [ _1.usual_starts_at, _1.choice ] }, [ t("2027-01-02 11:00"), "skip" ]
      n = Notification.find_by!(kind: "reschedule_requested")
      assert_equal [ users(:daniel), "all_later", nil ], [ n.user, n.data["scope"], n.data["until_on"] ]
      entry = Coach::Requests.new(coach).call(now: now)[:requests].find { _1[:id] == r.id }
      assert_equal "From Sun 20 Dec, every Sun at 9:00 am. Skipped: Sat 2 Jan.", entry[:change][:line]

      Answer.new(r, by: users(:daniel), accept: true, now: now).call
      assert_equal t("2026-12-20 09:00"), lesson.reload.starts_at
      assert_equal t("2026-12-12 11:00"), lessons(:chloe_today).reload.starts_at
      assert SeriesWeek.exists?(recurring_series: recurring_series(:chloe_saturdays), usual_starts_at: t("2027-01-02 11:00"), status: "skipped")
    end

    test "until a date: the period's last week, one of the series' weeks" do
      r = ask(t("2026-12-20 09:00"), scope: "until", until_on: Date.new(2027, 1, 2))
      assert_equal [ "until", Date.new(2027, 1, 2) ], [ r.scope, r.until_on ]
      assert_equal "2027-01-02", Notification.find_by!(kind: "reschedule_requested").data["until_on"]
    end

    test "a series change is refused: several times, a bad date or scope, a one-off lesson, a time outside the week, another change waiting" do
      assert_equal "one_time_for_series", refusal(t("2026-12-20 09:00"), t("2026-12-20 10:00"), scope: "all_later").code
      assert_equal "invalid_date", refusal(t("2026-12-20 09:00"), scope: "until").code
      assert_equal "invalid_date", refusal(t("2026-12-20 09:00"), scope: "until", until_on: Date.new(2027, 1, 3)).code
      assert_equal "invalid_scope", refusal(t("2026-12-20 09:00"), scope: "everything").code
      one_off = create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-18 07:00"), ends_at: t("2026-12-18 08:00"))
      assert_equal "invalid_scope", refusal(t("2026-12-20 09:00"), scope: "all_later", on: one_off).code
      assert_equal "slot_not_offered", refusal(t("2026-12-28 07:00"), scope: "all_later").code # more than 6 days from the usual day
      assert_equal "slot_not_offered", refusal(scope: "all_later").code
      coach.update!(minimum_notice_hours: 24)
      assert_equal "slot_not_offered", refusal(t("2026-12-13 07:00"), scope: "all_later", on: lessons(:chloe_today)).code
      assert_equal 0, RescheduleRequest.where(requested_by: users(:lisa)).count

      ask(t("2026-12-13 09:00"), scope: "all_later", on: lessons(:chloe_today))
      assert_equal "reschedule_waiting", refusal(t("2026-12-20 09:00"), scope: "all_later").code
    end

    test "taking a request back: it stops waiting, and another can be sent" do
      r = ask(t("2026-12-13 09:00"))
      assert_raises(ArgumentError) { TakeBack.new(r, by: users(:daniel), now: now).call }
      TakeBack.new(r, by: users(:lisa), now: now).call
      assert_equal "withdrawn", r.reload.status
      assert_not_includes Coach::Requests.waiting_reschedules(coach), r
      assert_equal t("2026-12-19 11:00"), lesson.reload.starts_at
      assert_equal r, TakeBack.new(r, by: users(:lisa), now: now).call, "a second tap answers as the first"
      assert Ask.open?(lesson, now: now)
      assert ask(t("2026-12-16 07:00")).persisted?
    end

    test "a request the coach has answered can't be taken back" do
      r = ask(t("2026-12-13 09:00"))
      Answer.new(r, by: users(:daniel), accept: false, now: now).call
      assert_equal "not_waiting", assert_raises(::Requests::Refused) { TakeBack.new(r, by: users(:lisa), now: now).call }.code
      assert_equal "declined", r.reload.status
    end

    test "the coach's lesson details leave out a request that was taken back" do
      r = ask(t("2026-12-13 09:00"))
      TakeBack.new(r, by: users(:lisa), now: now).call
      assert_nil Coach::LessonDetails.new(coach, lesson, now: now).call[:reschedule]
    end

    test "a coach whose account is switched off can't be asked to move a lesson" do
      users(:daniel).update_columns(switched_off_at: now)
      assert_equal "coach_off", refusal(t("2026-12-13 09:00")).code
      assert_empty RescheduleRequest.where(lesson: lesson)
    end
  end
end
