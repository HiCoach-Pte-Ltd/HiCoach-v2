require "test_helper"
require_relative "admin_test_helper"

# Staff cancelling a day for a coach who can't use their phone (Q78).
class AdminCoachDaysTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  NOW = "2026-12-19 08:00".freeze

  def coach = users(:daniel).coach_profile
  def lisa = users(:lisa)

  setup do
    Lesson.where(coach_profile: coach, starts_at: t("2026-12-19 00:00")..t("2026-12-20 23:59")).update_all(status: "declined")
    @first, @second = %w[11:00 14:00].map { lesson("2026-12-19 #{_1}") }
    @earlier = lesson("2026-12-19 07:00")
    @next_day = lesson("2026-12-20 11:00")
  end

  def lesson(start, **more)
    create_confirmed(learner: :chloe, payer: lisa, starts_at: t(start), ends_at: t(start) + 1.hour, **more)
  end

  def cancel(date: "2026-12-19", reason: "Their partner wrote: can't teach today")
    travel_to(t(NOW)) { post admin_coach_cancelled_day_path(coach), params: { date: date, reason: reason } }
  end

  test "the day's lessons to come are cancelled free, the family is told, and the coach gets no point" do
    sign_in_staff
    assert_no_difference -> { PenaltyPoint.count } do
      assert_difference -> { Notification.where(user: lisa, kind: "lesson_cancelled_by_coach").count }, 2 do
        cancel
      end
    end
    assert_redirected_to admin_coach_path(coach, anchor: "cancel-day")
    assert_equal "Cancelled 2 lessons on Sat 19 Dec. The students have been told.", flash[:notice]
    assert_equal %w[cancelled cancelled confirmed confirmed], [ @first, @second, @earlier, @next_day ].map { _1.reload.status }
    decided = @first.cancellation
    assert_equal [ "coach", nil, nil ], [ decided.reason, decided.note, decided.detail ]
    assert_not Cancellations::Rules.chargeable.exists?(id: decided.id)
    follow_redirect!
    assert_includes CGI.unescapeHTML(response.body), "Cancelled 2 lessons on Sat 19 Dec (Their partner wrote: can't teach today): Sam Staff"
  end

  test "the coach cancelling the same lesson pays and gives back the same, and gets the point" do
    sign_in_staff
    Lessons::CancelByCoach.new(coach, @second, reason: "other", scope: "this_lesson", now: t(NOW)).call
    assert_equal 1, PenaltyPoint.where(lesson: @second).count
    cancel
    by_staff, by_coach = [ @first, @second ].map { _1.reload.cancellation.attributes.except("id", "lesson_id", "created_at", "updated_at") }
    assert_equal by_coach, by_staff
  end

  test "a class that day is cancelled too, and one lesson that can't be cancelled leaves the whole day as it was" do
    listing = coach.coach_sports.create!(sport: sports(:tennis), hourly_rate_cents: 9000)
    group_class = travel_to(t("2026-12-18 08:00")) do
      params = { starts_at: t("2026-12-19 17:00").iso8601, duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2, sport_id: listing.sport_id,
                 rates: [ { students: 1, hourly_rate_cents: 9000 }, { students: 2, hourly_rate_cents: 6000 } ] }
      GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: Time.current).call
      made = coach.group_classes.find_by!(starts_at: t("2026-12-19 17:00"))
      GroupClasses::Join.new(made, lisa, now: Time.current, myself: true).call
      made
    end
    sign_in_staff
    refuse = ->(*) { raise Requests::Refused.new("class_started", "This class has started.") }
    GroupClasses::Cancel.stub(:new, refuse) { cancel }
    assert_equal "This class has started.", flash[:alert]
    assert_equal %w[confirmed confirmed open], [ @first.reload.status, @second.reload.status, group_class.reload.status ]

    assert_no_difference(-> { PenaltyPoint.count }) { cancel }
    assert_equal 1, Notification.where(user: lisa, kind: "class_cancelled").count
    assert_equal "Cancelled 2 lessons and 1 class on Sat 19 Dec. The students have been told.", flash[:notice]
    assert_equal %w[cancelled coach], [ group_class.reload.status, group_class.cancelled_reason ]
  end

  test "it needs a reason, a day with something left, and a signed-in staff member" do
    cancel
    assert_redirected_to admin_sign_in_path
    sign_in_staff
    cancel(reason: " ")
    assert_equal "Write why these lessons are cancelled.", flash[:alert]
    [ "2026-12-18", "2026-12-26", "soon" ].each do |date|
      cancel(date: date)
      assert_equal "Nothing is left to cancel on that day.", flash[:alert]
    end
    assert_equal "confirmed", @first.reload.status
    cancel
    cancel
    assert_equal "Nothing is left to cancel on that day.", flash[:alert]
    assert_equal 1, StaffAction.where(coach_profile: coach).count
  end

  test "the page offers each day of the next 7 with what is on it, and nothing for an account that is off" do
    sign_in_staff
    travel_to(t(NOW)) { get admin_coach_path(coach) }
    assert_select "#cancel-day option", "Sat 19 Dec: 2 lessons"
    assert_select "#cancel-day option", "Sun 20 Dec: 1 lesson"
    assert_select "#cancel-day form[data-ask] input[name=reason][required]", count: 1
    users(:daniel).update!(switched_off_at: t(NOW))
    travel_to(t(NOW)) { get admin_coach_path(coach) }
    assert_select "#cancel-day", count: 0
  end
end
