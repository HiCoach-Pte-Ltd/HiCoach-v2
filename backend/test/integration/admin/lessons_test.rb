require "test_helper"
require_relative "admin_test_helper"

# Lessons and response times in the admin panel (Joshua, 9 Dec 2026).
class AdminLessonsPagesTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  test "signed out, the pages ask to sign in" do
    get admin_lessons_path
    assert_redirected_to admin_sign_in_path
    get admin_response_times_path
    assert_redirected_to admin_sign_in_path
  end

  test "finding a student's lessons and opening one's history" do
    lesson = create_request(learner: :marcus, starts_at: t("2026-12-15 19:00"), ends_at: t("2026-12-15 20:00"))
    travel_to(t("2026-12-11 09:45")) { Requests::AcceptBooking.new(coach_profiles(:daniel), lesson, now: Time.current).call }
    sign_in_staff

    get admin_lessons_path(q: "Marcus")
    assert_response :ok
    assert_includes response.body, admin_lesson_path(lesson)

    get admin_lesson_path(lesson)
    assert_response :ok
    assert_includes response.body, "Booking asked for"
    assert_includes response.body, "Coach accepted"
    assert_includes response.body, "45 min"
  end

  test "a lesson made before the history began shows when it was made" do
    sign_in_staff
    get admin_lesson_path(lessons(:priya_next_sunday))
    assert_response :ok
    assert_includes response.body, "Made before HiCoach began recording each step"
  end

  test "nothing matches" do
    sign_in_staff
    get admin_lessons_path(q: "Nobody at all")
    assert_includes response.body, "No lesson or class matches"
  end

  test "the response times page" do
    sign_in_staff
    get admin_response_times_path
    assert_response :ok
    assert_includes response.body, "Coach answers a booking"
    assert_includes response.body, "Other side sees a cancellation"
  end
end
