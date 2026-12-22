require "test_helper"

# A student cancels a lesson in a browser, hicoach.app/home/lessons/<id>/cancel (spec, "Student
# side, 8 Dec 2026"). Lisa pays for Chloe's Saturday lessons with Daniel: today 11:00 am, Sat 19 Dec
# and Sat 2 Jan, each with 1 h of credit.
class WebCancelPagesTest < ActionDispatch::IntegrationTest
  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)
  def today = lessons(:chloe_today)
  def dec_19 = lessons(:chloe_dec_19)

  def sign_in_as_lisa
    post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/home" }
    assert_redirected_to "/home"
  end

  test "a booked lesson's page offers to cancel it" do
    at_sample_time do
      sign_in_as_lisa
      get "/home/lessons/#{dec_19.id}"
    end
    assert_includes response.body, %(href="/home/lessons/#{dec_19.id}/cancel">Cancel lesson)
  end

  test "a weekly lesson first asks what to cancel" do
    at_sample_time do
      sign_in_as_lisa
      get "/home/lessons/#{dec_19.id}/cancel"
    end
    assert_response :ok
    assert_includes response.body, "Do you want to cancel just this lesson, or this and all future lessons?"
    assert_includes response.body, %(href="/home/lessons/#{dec_19.id}/cancel?scope=this_lesson">Just this lesson)
    assert_includes response.body, %(href="/home/lessons/#{dec_19.id}/cancel?scope=all_later">This and all future lessons)
    assert_not_includes response.body, "Tell Daniel why"
  end

  test "before the window closes, cancelling one lesson is free and says until when" do
    at_sample_time do
      sign_in_as_lisa
      get "/home/lessons/#{dec_19.id}/cancel", params: { scope: "this_lesson" }
    end
    assert_response :ok
    assert_includes response.body, "Cancel Sat 19 Dec, 11:00 am?"
    assert_includes response.body, "Nothing is charged."
    assert_includes response.body, "Free to cancel until Fri 18 Dec, 11:00 am."
    assert_includes response.body, "Tell Daniel why (optional)"
    assert_includes response.body, "Keep the lesson"
  end

  test "inside the window, the page says what a late cancellation takes" do
    at_sample_time do
      sign_in_as_lisa
      get "/home/lessons/#{today.id}/cancel", params: { scope: "this_lesson" }
    end
    assert_includes response.body, "It&#39;s less than 24 hours before the lesson, so your 1 h of credit for the lesson is used and doesn&#39;t come back."
    assert_not_includes response.body, "Free to cancel until"
  end

  test "this and all future lessons lists each lesson with what it costs" do
    at_sample_time do
      sign_in_as_lisa
      get "/home/lessons/#{today.id}/cancel", params: { scope: "all_later" }
    end
    assert_includes response.body, "Cancel every lesson from Sat 12 Dec?"
    assert_includes response.body, "Your Saturday 11:00 am lessons with Daniel stop"
    assert_includes response.body, "Sat 19 Dec, 11:00 am"
    assert_includes response.body, "Sat 2 Jan, 11:00 am"
    assert_includes response.body, "Cancel these 3 lessons"
    assert_includes response.body, "Keep the lessons"
    # One row a lesson, its cost as the service words it; today's, inside the window, in Danger.
    assert_select "ul.web-cost-rows li", 3
    assert_select "ul.web-cost-rows li:first-child .web-cost-when", "Sat 12 Dec, 11:00 am"
    assert_select "ul.web-cost-rows li:first-child .web-cost.web-cost-charged"
    # One button, the destructive one, then the quiet way back to the lesson.
    assert_select ".web-detail button[type=submit]", 1
    assert_select ".web-detail form button.web-button-danger", "Cancel these 3 lessons"
    assert_select "a.web-keep[href=?]", "/home/lessons/#{today.id}", "Keep the lessons"
  end

  test "a note with a NUL character is kept without it, and a note that isn't text is no note" do
    at_sample_time do
      sign_in_as_lisa
      post "/home/lessons/#{dec_19.id}/cancel", params: { scope: "this_lesson", note: "School\u0000 camp" }
      assert_redirected_to "/home/lessons/#{dec_19.id}"
      assert_equal "School camp", dec_19.reload.cancellation.note

      post "/home/lessons/#{today.id}/cancel", params: { scope: "this_lesson", note: [ "a", "b" ] }
      assert_redirected_to "/home/lessons/#{today.id}"
      assert_nil today.reload.cancellation.note
    end
  end

  test "cancelling one lesson: it is cancelled, Daniel is told and the page says so" do
    at_sample_time do
      sign_in_as_lisa
      post "/home/lessons/#{dec_19.id}/cancel", params: { scope: "this_lesson", note: "School camp" }
      assert_redirected_to "/home/lessons/#{dec_19.id}"
      follow_redirect!
    end
    assert_equal [ "cancelled", "School camp" ], [ dec_19.reload.status, dec_19.cancellation.note ]
    assert_equal users(:daniel), Notification.find_by!(kind: "lesson_cancelled_by_student").user
    assert_includes response.body, "The lesson is cancelled. Daniel has been told."
    assert_includes response.body, "You cancelled this lesson on Sat 12 Dec. Nothing is charged."
    assert_not_includes response.body, "Cancel lesson"
  end

  test "a late cancellation the coach gave credit back for says who gave it back" do
    at_sample_time do
      sign_in_as_lisa
      post "/home/lessons/#{today.id}/cancel", params: { scope: "this_lesson" }
      get "/home/lessons/#{today.id}"
      assert_includes response.body, "It was a late cancellation, so the lesson is charged."
      assert_not_includes response.body, "gave back"
      Waivers::Set.new(coach_profiles(:daniel), today, minutes: 30, now: Time.current).call
      get "/home/lessons/#{today.id}"
    end
    assert_includes response.body, "You cancelled this lesson on Sat 12 Dec. It was a late cancellation, so the lesson is charged. " \
                                   "Daniel gave back 30 min of credit."
  end

  test "cancelling this and all future lessons ends the weekly lesson" do
    at_sample_time do
      sign_in_as_lisa
      post "/home/lessons/#{today.id}/cancel", params: { scope: "all_later" }
      follow_redirect!
    end
    assert_equal "cancelled", recurring_series(:chloe_saturdays).reload.status
    assert_includes response.body, "3 lessons are cancelled, and the weekly lesson has stopped. Daniel has been told."
    assert_includes response.body, "You cancelled this lesson on Sat 12 Dec. It was a late cancellation, so the lesson is charged."
  end

  test "a lesson that can't be cancelled any more goes back to its page with the reason" do
    at_sample_time do
      sign_in_as_lisa
      post "/home/lessons/#{dec_19.id}/cancel", params: { scope: "this_lesson" }
      get "/home/lessons/#{dec_19.id}/cancel"
      assert_redirected_to "/home/lessons/#{dec_19.id}"
      post "/home/lessons/#{dec_19.id}/cancel", params: { scope: "this_lesson" }
      follow_redirect!
    end
    assert_includes response.body, "That lesson can&#39;t be cancelled: it has started, or it isn&#39;t booked."
    assert_equal 1, Cancellation.where(lesson: dec_19).count
  end

  test "someone else's lesson isn't found, and signed out goes to the home" do
    other = lessons(:alex_next_sunday)
    get "/home/lessons/#{other.id}/cancel"
    assert_redirected_to student_home_page_path(return_to: request.path)
    post "/home/lessons/#{other.id}/cancel"
    assert_redirected_to "/home"
    at_sample_time do
      sign_in_as_lisa
      get "/home/lessons/#{other.id}/cancel"
      assert_response :not_found
      post "/home/lessons/#{other.id}/cancel", params: { scope: "this_lesson" }
      assert_response :not_found
    end
    assert_equal "confirmed", other.reload.status
  end
end
