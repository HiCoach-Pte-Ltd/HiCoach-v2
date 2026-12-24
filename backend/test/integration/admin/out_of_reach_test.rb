require "test_helper"
require_relative "admin_test_helper"

# After hours without Airwallex, staff read on every page what was cancelled for it.
class AdminOutOfReachTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  setup do
    travel_to t("2026-12-14 09:00")
    sign_in_staff
  end

  test "every page says how many lessons were cancelled because Airwallex couldn't be reached, and opens just those" do
    later = lost_lesson("2026-12-15 08:00", "2026-12-14 08:00")
    sooner = lost_lesson("2026-12-15 07:00", "2026-12-14 07:00")
    others = [ lost_lesson("2026-12-14 20:00", "2026-12-13 08:59"), lost_lesson("2026-12-15 10:00", "2026-12-14 08:30", detail: nil),
               lost_lesson("2026-12-15 12:00", "2026-12-14 08:30", detail: "not_approved") ]

    [ admin_chats_path, admin_payouts_path ].each do |page|
      get page
      assert_equal "2 lessons were cancelled in the last 24 hours because Airwallex couldn't be reached. See which", line
    end
    get css_select(".admin-main > .admin-note a").sole["href"]
    assert_response :ok
    assert_select "h2", "Lessons cancelled in the last 24 hours because Airwallex couldn't be reached"
    assert_equal [ sooner, later ].map { admin_lesson_path(_1) }, css_select("td:nth-child(2) a").pluck("href")
    others.each { |lesson| assert_select "a[href=?]", admin_lesson_path(lesson), 0 }
    assert_nil line, "the list says it itself"

    get admin_lesson_path(sooner)
    get css_select(".admin-back a").sole["href"]
    assert_select "h2", "Lessons cancelled in the last 24 hours because Airwallex couldn't be reached"
  end

  test "a student's place in a class that was lost for it is told too, and the class is listed" do
    place = place_in_class
    place.update!(status: "cancelled", cancelled_reason: "out_of_reach", cancelled_at: t("2026-12-14 02:00"))
    get admin_chats_path
    assert_equal "1 place in a group class was lost in the last 24 hours because Airwallex couldn't be reached. See which", line
    get admin_lessons_path(view: "out_of_reach")
    assert_select "h2", "Group classes where a student lost the place in the last 24 hours because Airwallex couldn't be reached"
    assert_select "a[href=?]", admin_group_class_path(place.group_class)

    lost_lesson("2026-12-15 08:00", "2026-12-14 08:00")
    get admin_chats_path
    assert_equal "1 lesson was cancelled and 1 place in a group class was lost in the last 24 hours because Airwallex couldn't be reached. See which", line

    # Taken again since: it isn't lost any more.
    place.update!(status: "confirmed", cancelled_reason: nil, cancelled_at: nil)
    get admin_chats_path
    assert_equal "1 lesson was cancelled in the last 24 hours because Airwallex couldn't be reached. See which", line
  end

  test "no line when there were none, and the list says so" do
    get admin_chats_path
    assert_nil line
    get admin_lessons_path(view: "out_of_reach")
    assert_select ".admin-empty", "Nothing was cancelled in the last 24 hours because Airwallex couldn't be reached."
  end

  private

  # Not on paper: a page printed for a bank's dispute has no word of other lessons.
  def line = css_select(".admin-main > .admin-note.admin-no-print").first&.text&.squish

  def place_in_class
    coach = coach_profiles(:daniel)
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    give_card(users(:marcus))
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
               min_students: 1, title: "Beginners' clinic", rates: [ { students: 1, hourly_rate_cents: 6000 }, { students: 2, hourly_rate_cents: 5000 } ] }
    group_class = GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: Time.current).call
    GroupClasses::Join.new(group_class, users(:marcus), now: Time.current, myself: true).call
    group_class.places.sole
  end

  def lost_lesson(starts, cancelled, detail: "out_of_reach")
    lesson = create_confirmed(learner: :marcus, starts_at: t(starts), ends_at: t(starts) + 1.hour)
    lesson.update!(status: "cancelled")
    Cancellation.create!(lesson: lesson, reason: "failed_hold", detail: detail, inside_window: false, cancelled_at: t(cancelled))
    lesson
  end
end
