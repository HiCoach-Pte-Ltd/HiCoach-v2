require "test_helper"

module Reschedules
  class ProposeTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)

    def propose(fixture, starts_at, scope: "this_lesson", at: now)
      lesson = fixture.is_a?(Lesson) ? fixture : lessons(fixture)
      Propose.new(coach, lesson, starts_at: starts_at, scope: scope, now: at).call
    end

    def refusal(fixture, starts_at, **options)
      assert_raises(Requests::Refused) { propose(fixture, starts_at, **options) }
    end

    test "sending Sun 13 Dec 9:00 am to Lisa makes a waiting request; the lesson stays put" do
      r = propose(:chloe_today, t("2026-12-13 09:00"))
      assert_equal [ "waiting", users(:daniel), "this_lesson" ], [ r.status, r.requested_by, r.scope ]
      assert_equal [ t("2026-12-13 09:00"), t("2026-12-13 10:00") ], [ r.new_starts_at, r.new_ends_at ]
      assert_equal t("2026-12-12 11:00"), lessons(:chloe_today).reload.starts_at
      n = Notification.find_by!(user: users(:lisa), kind: "reschedule_proposed")
      assert_equal [ lessons(:chloe_today), recurring_series(:chloe_saturdays) ], [ n.lesson, n.recurring_series ]
      assert_equal({ "starts_at" => "2026-12-13T09:00:00+08:00", "ends_at" => "2026-12-13T10:00:00+08:00" }, n.data)
    end

    test "the request keeps the lesson's length" do
      long = create_confirmed(learner: :marcus, starts_at: t("2026-12-14 07:00"), ends_at: t("2026-12-14 08:30"))
      assert_equal t("2026-12-16 08:30"), propose(long, t("2026-12-16 07:00")).new_ends_at
    end

    test "a one-off lesson can be moved; a time someone else only asked for is still offered" do
      r = propose(:priya_next_sunday, t("2026-12-13 07:00"))   # Alex Tan's waiting request is for 7:00 am
      assert_equal users(:priya), Notification.find_by!(kind: "reschedule_proposed").user
      assert_equal "waiting", r.status
    end

    test "a time the picker does not offer is refused" do
      assert_equal "slot_not_offered", refusal(:chloe_today, t("2026-12-13 08:00")).code   # Priya Lim's lesson
      assert_equal "slot_not_offered", refusal(:chloe_today, t("2026-12-15 19:00")).code   # busy
      assert_equal "slot_not_offered", refusal(:chloe_today, t("2026-12-13 09:30")).code   # not on the hour
      assert_equal "slot_not_offered", refusal(:chloe_today, t("2026-12-18 09:00")).code   # Friday, a day off
      assert_equal "slot_not_offered", refusal(:chloe_today, t("2026-12-26 09:00")).code   # the holiday
      assert_equal "slot_not_offered", refusal(:chloe_today, t("2026-12-12 11:00")).code   # where it already is
      assert_equal "slot_not_offered", refusal(:chloe_today, t("2026-12-12 07:00")).code   # started
      assert_equal "slot_not_offered", refusal(:chloe_today, t("2027-01-17 07:00")).code   # past the picker's 4 weeks
      assert_equal "slot_not_offered", refusal(:chloe_today, nil).code
      assert_equal 0, RescheduleRequest.where(requested_by: users(:daniel)).count
    end

    test "the last date the picker offers can be sent; the day after can't" do
      at = t("2026-12-14 08:00")   # Mon: the last offered date is Sat 16 Jan (today + 33)
      assert_equal "slot_not_offered", refusal(:chloe_dec_19, t("2027-01-17 07:00"), at: at).code
      assert_equal t("2027-01-16 07:00"), propose(:chloe_dec_19, t("2027-01-16 07:00"), at: at).new_starts_at
    end

    test "a time a series holds is refused" do
      lesson = create_confirmed(learner: :marcus, starts_at: t("2027-01-05 17:00"), ends_at: t("2027-01-05 18:00"))
      assert_equal "slot_not_offered", refusal(lesson, t("2027-01-04 19:00"), at: t("2027-01-01 09:00")).code   # Ravi Nair's Mondays
      assert propose(lesson, t("2027-01-04 18:00"), at: t("2027-01-01 09:00"))
    end

    test "a lesson with a reschedule waiting, from either side, is refused" do
      assert_equal "reschedule_waiting", refusal(:alex_next_sunday, t("2026-12-13 09:00")).code
    end

    test "test_second_call_changes_nothing" do
      propose(:chloe_today, t("2026-12-13 09:00"))
      assert_no_difference([ "RescheduleRequest.count", "Notification.count" ]) do
        assert_equal "reschedule_waiting", refusal(:chloe_today, t("2026-12-13 09:00")).code
      end
    end

    test "a lesson that has started, or isn't confirmed, is not reschedulable" do
      assert_equal "not_reschedulable", refusal(:marcus_today, t("2026-12-13 09:00"), at: t("2026-12-12 09:00")).code
      assert_equal "not_reschedulable", refusal(:james_wong_cancelled, t("2026-12-13 09:00")).code
      assert_equal "not_reschedulable", refusal(:james_wu_request, t("2026-12-13 09:00")).code
    end

    test "a scope that isn't one of the three is refused" do
      assert_equal "invalid_scope", refusal(:chloe_today, t("2026-12-13 09:00"), scope: "every_other_week").code
    end

    test "after sending, the lesson shows the request and can't be rescheduled again" do
      propose(:chloe_today, t("2026-12-13 09:00"))
      d = Coach::LessonDetails.new(coach, lessons(:chloe_today).reload, now: now).call
      assert_equal [ "coach", "waiting" ], d[:reschedule].values_at(:requested_by, :status)
      refute_includes d[:actions], "reschedule"
    end

    test "Lisa accepting moves the lesson" do
      r = propose(:chloe_today, t("2026-12-13 09:00"))
      Answer.new(r, by: users(:lisa), accept: true, now: now).call
      assert_equal t("2026-12-13 09:00"), lessons(:chloe_today).reload.starts_at
    end

    test "a student whose account is switched off isn't sent a new time" do
      users(:lisa).update_columns(switched_off_at: now)
      assert_equal "person_switched_off", refusal(:chloe_today, t("2026-12-13 09:00")).code
      assert_empty RescheduleRequest.where(lesson: lessons(:chloe_today))
      assert_empty Notification.where(kind: "reschedule_proposed")
    end
  end
end
