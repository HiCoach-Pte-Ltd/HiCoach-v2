require "test_helper"

# A student asks to move a lesson in a browser, hicoach.app/home/lessons/<id>/move, and can take
# the request back (spec, "Student side, 8 Dec 2026"). Lisa pays for Chloe's Sat 19 Dec 11:00 am
# lesson with Daniel; it is Sat 12 Dec 2026, 8:45 am.
class WebLessonMovePagesTest < ActionDispatch::IntegrationTest
  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)
  def coach = coach_profiles(:daniel)
  def lesson = lessons(:chloe_dec_19)
  def page = "/home/lessons/#{lesson.id}"

  def sign_in_as_lisa
    post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/home" }
    assert_redirected_to "/home"
  end

  test "a booked lesson's page offers to move it" do
    at_sample_time do
      sign_in_as_lisa
      get page
      assert_includes response.body, %(href="#{page}/move">Move lesson)
    end
  end

  test "the move page lists Daniel's free times to tick" do
    at_sample_time do
      sign_in_as_lisa
      get "#{page}/move"
      assert_response :ok
      assert_includes response.body, "Move Sat 19 Dec, 11:00 am"
      assert_includes response.body, "Pick one or more times that suit you. Daniel accepts one of them, or declines."
      assert_includes response.body, "Until Daniel accepts, the lesson stays at Sat 19 Dec, 11:00 am. Moving a lesson is free."
      assert_includes response.body, %(type="checkbox" name="times[]" value="2026-12-13T09:00:00+08:00")
      assert_includes response.body, %(value="2026-12-16T07:00:00+08:00")
      # Priya's lesson, and Daniel's holiday.
      assert_not_includes response.body, %(value="2026-12-13T08:00:00+08:00")
      assert_not_includes response.body, %(value="2026-12-25)
      assert_includes response.body, "Note for Daniel (optional)"
      assert_includes response.body, "Ask Daniel"
    end
  end

  test "a coach who takes one time shows round buttons, and says so" do
    coach.update!(reschedule_times_limit: 1)
    at_sample_time do
      sign_in_as_lisa
      get "#{page}/move"
      assert_includes response.body, "Pick a time that suits you. Daniel accepts it, or declines."
      assert_includes response.body, %(type="radio" name="times[]")
    end
  end

  test "sending the request: Daniel has it, and the lesson's page shows it with Take back request" do
    at_sample_time do
      sign_in_as_lisa
      post "#{page}/move", params: { times: [ "2026-12-13T09:00:00+08:00", "2026-12-16T07:00:00+08:00" ], note: "School concert" }
      assert_redirected_to page
      follow_redirect!
      request = RescheduleRequest.find_by!(lesson: lesson, requested_by: users(:lisa))
      assert_equal [ "waiting", "School concert", 2 ], [ request.status, request.student_note_for_coach, request.times.size ]
      assert_includes response.body, "Daniel has your request. Until Daniel accepts, the lesson stays at Sat 19 Dec, 11:00 am."
      assert_includes response.body, "You asked to move this lesson"
      assert_includes response.body, "The times you offered: Sun 13 Dec, 9:00 am; Wed 16 Dec, 7:00 am."
      assert_includes response.body, %(action="#{page}/requests/#{request.id}/take_back")
      assert_not_includes response.body, "Move lesson"

      get "#{page}/move"
      assert_redirected_to page
    end
  end

  test "taking the request back" do
    at_sample_time do
      sign_in_as_lisa
      post "#{page}/move", params: { times: [ "2026-12-13T09:00:00+08:00" ] }
      request = RescheduleRequest.find_by!(lesson: lesson, requested_by: users(:lisa))
      post "#{page}/requests/#{request.id}/take_back"
      assert_redirected_to page
      follow_redirect!
      assert_equal "withdrawn", request.reload.status
      assert_includes response.body, "Your request is taken back. The lesson stays at Sat 19 Dec, 11:00 am."
      assert_includes response.body, "Move lesson"

      post "#{page}/requests/#{request.id}/take_back"
      follow_redirect!
      assert_includes response.body, "That request isn&#39;t waiting for an answer any more."
    end
  end

  test "no time ticked, or a time that isn't free, goes back to the move page with the reason" do
    at_sample_time do
      sign_in_as_lisa
      post "#{page}/move"
      assert_redirected_to "#{page}/move"
      post "#{page}/move", params: { times: [ "2026-12-13T08:00:00+08:00" ] }
      assert_redirected_to "#{page}/move"
      follow_redirect!
      assert_includes response.body, "That time isn&#39;t free any more. Pick another time."
      post "#{page}/move", params: { times: [ "not a time" ] }
      assert_redirected_to "#{page}/move"
      assert_equal 0, RescheduleRequest.where(lesson: lesson).count
    end
  end

  test "a coach who takes no requests: no Move lesson, and the page says why" do
    coach.update!(reschedule_times_limit: 0)
    at_sample_time do
      sign_in_as_lisa
      get page
      assert_not_includes response.body, "Move lesson"
      assert_includes response.body, "Daniel doesn&#39;t take requests to move a lesson. Message Daniel, or cancel the lesson."
      get "#{page}/move"
      assert_redirected_to page
      post "#{page}/move", params: { times: [ "2026-12-13T09:00:00+08:00" ] }
      assert_redirected_to page
      assert_equal 0, RescheduleRequest.where(lesson: lesson).count
    end
  end

  test "not found: someone else's lesson or request; signed out goes home" do
    other = lessons(:alex_next_sunday)
    get "#{page}/move"
    assert_redirected_to "/home"
    post "#{page}/move"
    assert_redirected_to "/home"
    at_sample_time do
      sign_in_as_lisa
      get "/home/lessons/#{other.id}/move"
      assert_response :not_found
      post "/home/lessons/#{other.id}/move", params: { times: [ "2026-12-13T09:00:00+08:00" ] }
      assert_response :not_found
      post "/home/lessons/#{other.id}/requests/#{reschedule_requests(:alex_moves_sunday).id}/take_back"
      assert_response :not_found
      coach_request = Reschedules::Propose.new(coach, lessons(:chloe_today), times: [ t("2026-12-13 09:00") ], now: Time.current).call
      post "/home/lessons/#{lessons(:chloe_today).id}/requests/#{coach_request.id}/take_back"
      assert_response :not_found
      assert_equal "waiting", coach_request.reload.status
    end
  end
end
