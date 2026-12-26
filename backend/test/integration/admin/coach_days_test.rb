require "test_helper"
require_relative "admin_test_helper"

# Staff closing a day for a coach who can't use their phone (Q78).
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

  def close(date: "2026-12-19", reason: "Their partner wrote: can't teach today")
    travel_to(t(NOW)) { post admin_coach_closed_day_path(coach), params: { date: date, reason: reason } }
  end

  test "the day becomes a holiday: its lessons to come are cancelled free, the family is told once, and the coach gets no point" do
    sign_in_staff
    assert_no_difference -> { PenaltyPoint.count } do
      assert_difference -> { Notification.where(user: lisa, kind: "coach_holiday").count }, 1 do
        close
      end
    end
    assert_redirected_to admin_coach_path(coach, anchor: "close-day")
    assert_equal "Sat 19 Dec is closed: 2 lessons cancelled. The students have been told.", flash[:notice]
    assert_equal %w[cancelled cancelled confirmed confirmed], [ @first, @second, @earlier, @next_day ].map { _1.reload.status }
    assert_not Cancellations::Rules.chargeable.exists?(lesson_id: [ @first.id, @second.id ])
    assert CoachHoliday.exists?(coach_profile: coach, starts_on: "2026-12-19", ends_on: "2026-12-19")
    follow_redirect!
    assert_includes CGI.unescapeHTML(response.body), "Closed Sat 19 Dec, 2 lessons cancelled (Their partner wrote: can't teach today): Sam Staff"
  end

  test "a lesson booked since the page was opened isn't cancelled unseen: the page says what is booked now, and one more press closes the day" do
    sign_in_staff
    value = lambda do
      travel_to(t(NOW)) { get admin_coach_path(coach) }
      css_select("#close-day option").find { _1["value"].start_with?("2026-12-19") }
    end
    shown = value.call
    assert_equal "Sat 19 Dec: 2 lessons", shown.text
    third = lesson("2026-12-19 16:00")

    close(date: shown["value"])
    assert_equal "Nothing is closed: more is booked than when you opened this page. Sat 19 Dec: 3 lessons. Check it below, then press again.", flash[:alert]
    assert_equal %w[confirmed confirmed confirmed], [ @first, @second, third ].map { _1.reload.status }

    shown = value.call["value"]
    third.update!(status: "declined")
    close(date: shown)
    assert_equal "Sat 19 Dec is closed: 2 lessons cancelled. The students have been told.", flash[:notice], "less than the page said is no reason to wait"
  end

  test "the coach setting the same holiday changes the same things, and gets the points" do
    kept = lambda do |&set|
      seen = nil
      ActiveRecord::Base.transaction(requires_new: true) do
        set.call
        cancelled = Cancellation.where(lesson: [ @first, @second ]).order(:lesson_id).map { _1.attributes.except("id", "coach_holiday_id", "created_at", "updated_at") }
        seen = [ cancelled, PenaltyPoint.where(lesson: [ @first, @second ]).count ]
        raise ActiveRecord::Rollback
      end
      seen
    end
    staff = sign_in_staff
    day = Date.new(2026, 12, 19)
    by_coach, points = kept.call { Holidays::Set.new(coach, starts_on: day, ends_on: day, now: t(NOW)).call }
    by_staff, none = kept.call { Admin::CoachDays.new(coach, now: t(NOW)).close("2026-12-19", reason: "Ill", by: staff) }
    assert_equal by_coach, by_staff
    assert_equal [ 2, 0 ], [ points, none ]
  end

  test "nothing can land on the day afterwards: the coach's offer to move a lesson there lapses, and a request for it is declined" do
    offer = RescheduleRequest.create!(lesson: @next_day, requested_by: users(:daniel), scope: "this_lesson", status: "waiting",
                                      new_starts_at: t("2026-12-19 17:00"), new_ends_at: t("2026-12-19 18:00"))
    asked = lesson("2026-12-19 19:00", status: "waiting_for_coach")
    sign_in_staff
    close
    assert_equal %w[lapsed declined confirmed], [ offer.reload.status, asked.reload.status, @next_day.reload.status ]
    assert CoachHoliday.overlapping(coach.id, t("2026-12-19 17:00"), t("2026-12-19 18:00"))
  end

  test "a class that day is cancelled too, and a day that can't be closed whole is left as it was" do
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
    refuse = ->(*, **) { raise Requests::Refused.new("class_started", "This class has started.") }
    GroupClasses::Close.stub(:call, refuse) { close }
    assert_equal "This class has started.", flash[:alert]
    assert_equal %w[confirmed confirmed open], [ @first.reload.status, @second.reload.status, group_class.reload.status ]
    assert_not CoachHoliday.exists?(coach_profile: coach, starts_on: "2026-12-19")

    assert_no_difference(-> { PenaltyPoint.count }) { close }
    assert_equal "Sat 19 Dec is closed: 2 lessons and 1 class cancelled. The students have been told.", flash[:notice]
    assert_equal %w[cancelled holiday], [ group_class.reload.status, group_class.cancelled_reason ]
  end

  test "a link nobody has claimed closes, and nobody is said to be told" do
    [ @first, @second ].each { _1.update!(status: "declined") }
    link = lesson("2026-12-19 15:00", status: "waiting_for_student", created_via: "payment_link")
    link.update!(payer: nil)
    sign_in_staff
    close
    assert_equal "cancelled", link.reload.status
    assert_equal "Sat 19 Dec is closed: 1 lesson cancelled.", flash[:notice]
  end

  test "it needs a reason, one of the next 7 days, a signed-in staff member and an account that is on" do
    close
    assert_redirected_to admin_sign_in_path
    sign_in_staff
    close(reason: " ")
    assert_equal "Write why this day is closed.", flash[:alert]
    [ "2026-12-18", "2026-12-26", "soon" ].each do |date|
      close(date: date)
      assert_equal "Pick one of the next 7 days.", flash[:alert]
    end
    users(:daniel).update!(switched_off_at: t(NOW))
    close
    assert_equal "Daniel Reyes's account is off, so there is nothing to close.", flash[:alert]
    assert_equal "confirmed", @first.reload.status
    users(:daniel).update!(switched_off_at: nil)
    close
    close
    assert_equal "Daniel Reyes has a holiday on that day already.", flash[:alert]
    assert_equal 1, StaffAction.where(coach_profile: coach).count
  end

  test "the page offers each of the next 7 days that isn't a holiday, with what is on it, and nothing for an account that is off" do
    CoachHoliday.create!(coach_profile: coach, starts_on: "2026-12-21", ends_on: "2026-12-21")
    sign_in_staff
    travel_to(t(NOW)) { get admin_coach_path(coach) }
    assert_select "#close-day option", "Sat 19 Dec: 2 lessons"
    assert_select "#close-day option", "Sun 20 Dec: 1 lesson"
    assert_select "#close-day option", text: /21 Dec/, count: 0
    assert_select "#close-day form[data-ask] input[name=reason][required]", count: 1
    # {date} is the line picked: "Sat 19 Dec: 2 lessons" (admin/shared/_ask).
    assert_equal "Close this day for Daniel Reyes?\n\n{date}\n\nWhat is booked is cancelled and the students are told at once. Not every lesson comes back if the day is opened again.",
                 css_select("#close-day form").sole["data-ask"]
    users(:daniel).update!(switched_off_at: t(NOW))
    travel_to(t(NOW)) { get admin_coach_path(coach) }
    assert_select "#close-day", count: 0
  end
end
