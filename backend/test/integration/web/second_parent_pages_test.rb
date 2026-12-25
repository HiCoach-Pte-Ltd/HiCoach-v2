require "test_helper"

# The second parent in a browser (spec, "Parents and children", 9 Dec 2026). Sat 12 Dec 2026,
# 8:45 am: Lisa pays for her daughter Chloe's Saturday 11:00 am lessons with Daniel (today, Sat 19
# Dec and Sat 2 Jan, each with 1 h of credit). Her husband Tom joined as Chloe's parent through
# Lisa's link.
class WebSecondParentPagesTest < ActionDispatch::IntegrationTest
  setup { ParentLinks.accept(ParentLinks.create(lisa, chloe, now: t("2026-12-12 08:00")), tom, now: t("2026-12-12 08:00")) }

  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)
  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def chloe = learners(:chloe)
  def today = lessons(:chloe_today)
  def dec_19 = lessons(:chloe_dec_19)
  def page = "/home/lessons/#{dec_19.id}"

  def tom
    @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse",
                          whatsapp_number: "+6591239999")
  end

  def sign_in(user)
    post "/auth/password", params: { email: user.email, password: "correct-horse", return_to: "/home" }
    assert_redirected_to "/home"
  end

  def sign_out = delete("/auth", params: { return_to: "/home" })

  def told = Notification.where(user: lisa, kind: "lesson_changed_by_parent")

  test "Tom's home lists the lessons Lisa booked for Chloe" do
    at_sample_time do
      sign_in(tom)
      get "/home"
    end
    assert_response :ok
    assert_includes response.body, %(<span class="web-agenda-title">Chloe&#39;s backhand with Daniel</span>)
    assert_includes response.body, "<span>Chloe</span>"
    assert_includes response.body, %(href="/home/lessons/#{today.id}")
    assert_includes response.body, %(href="#{page}")
    assert_includes response.body, "Daniel Reyes"
  end

  test "the lesson's page says who pays, and offers Tom to move or cancel it" do
    at_sample_time do
      sign_in(tom)
      get "/home/lessons/#{today.id}"
      assert_response :ok
      assert_select ".web-fact", text: /Paid by\s*Lisa Moh/
      assert_select ".web-notes-label", "From Lisa"
      assert_includes response.body, "Cancel lesson"
      get page
      assert_includes response.body, %(href="#{page}/move">Move lesson)

      sign_out
      sign_in(lisa)
      get "/home/lessons/#{today.id}"
      assert_not_includes response.body, "Paid by"
      assert_select ".web-notes-label", "From you"
    end
  end

  test "cancelling late, the page tells Tom that Lisa's credit is used" do
    at_sample_time do
      sign_in(tom)
      get "/home/lessons/#{today.id}/cancel", params: { scope: "this_lesson" }
    end
    assert_response :ok
    assert_includes response.body, "so Lisa&#39;s 1 h of credit for the lesson is used and doesn&#39;t come back."
  end

  test "Tom cancels a lesson: each parent's page says who cancelled, and Lisa is told" do
    at_sample_time do
      sign_in(tom)
      post "#{page}/cancel", params: { scope: "this_lesson" }
      assert_redirected_to page
      follow_redirect!
      assert_equal [ "cancelled", tom ], [ dec_19.reload.status, dec_19.cancellation.cancelled_by ]
      assert_includes response.body, "You cancelled this lesson on Sat 12 Dec. Nothing is charged."
      assert_equal "cancelled", told.sole.data["change"]

      sign_out
      sign_in(lisa)
      get page
      assert_includes response.body, "Tom cancelled this lesson on Sat 12 Dec. Nothing is charged."
    end
  end

  test "a lesson of Lisa's cancelled with nothing charged doesn't tell Tom that Lisa paid" do
    at_sample_time do
      sign_in(tom)
      get page
      assert_select ".web-fact", text: /Paid by\s*Lisa Moh/
      Payments::HoldFailed.new(dec_19, now: Time.current).call
      get page
      assert_includes response.body, "This lesson was cancelled because no card was saved. Nothing is charged."
      assert_select ".web-fact", text: /Paid by/, count: 0
    end
  end

  test "a lesson of Lisa's that Tom cancels too late to be free still says who pays" do
    at_sample_time do
      sign_in(tom)
      post "/home/lessons/#{today.id}/cancel", params: { scope: "this_lesson" }
      get "/home/lessons/#{today.id}"
      assert_equal "cancelled", today.reload.status
      assert_select ".web-fact", text: /Paid by\s*Lisa Moh/
    end
  end

  test "with every lesson of Chloe's gone, Tom still has her coach" do
    CoachStudent.create!(coach_profile: coach, learner: chloe, payer: lisa, joined_on: "2026-12-01")
    RecurringSeries.where(learner: chloe).update_all(status: "cancelled")
    Lesson.where(learner: chloe).update_all(status: "cancelled")
    at_sample_time do
      sign_in(tom)
      get "/home"
    end
    assert_includes response.body, %(href="/daniel-reyes")
    assert_not_includes response.body, "No lessons yet"
  end

  test "Tom asks to move a lesson: Lisa sees who asked, and can take the request back" do
    at_sample_time do
      sign_in(tom)
      post "#{page}/move", params: { times: [ "2026-12-13T09:00:00+08:00", "2026-12-16T07:00:00+08:00" ] }
      assert_redirected_to page
      follow_redirect!
      request = RescheduleRequest.find_by!(lesson: dec_19, requested_by: tom)
      assert_includes response.body, "You asked to move this lesson"
      assert_includes response.body, "The times you offered: Sun 13 Dec, 9:00 am; Wed 16 Dec, 7:00 am."
      assert_equal "asked_to_move", told.sole.data["change"]

      sign_out
      sign_in(lisa)
      get "/home"
      assert_includes response.body, "Asked to move to one of 2 new times."
      get page
      assert_includes response.body, "Tom asked to move this lesson"
      assert_includes response.body, "The times Tom offered: Sun 13 Dec, 9:00 am; Wed 16 Dec, 7:00 am."
      assert_not_includes response.body, "Move lesson"

      post "#{page}/requests/#{request.id}/take_back"
      assert_redirected_to page
      follow_redirect!
      assert_equal "withdrawn", request.reload.status
      assert_includes response.body, "The request is taken back. The lesson stays on Sat 19 Dec, 11:00 am."
      assert_includes response.body, "Move lesson"
    end
  end

  test "Tom accepts Daniel's request to move a lesson, and Lisa is told" do
    at_sample_time do
      todays = "/home/lessons/#{today.id}"
      request = Reschedules::Propose.new(coach, today, times: [ t("2026-12-13 09:00") ], now: Time.current).call
      sign_in(tom)
      get "/home"
      assert_includes response.body, "Move to Sun 13 Dec, 9:00 am?"
      get todays
      assert_includes response.body, "Daniel asks to move this lesson"
      assert_includes response.body, %(action="#{todays}/requests/#{request.id}/accept")

      post "#{todays}/requests/#{request.id}/accept", params: { starts_at: "2026-12-13T09:00:00+08:00" }
      assert_redirected_to todays
      assert_equal [ t("2026-12-13 09:00"), "accepted", tom ], [ today.reload.starts_at, request.reload.status, request.answered_by ]
      assert Notification.exists?(user: users(:daniel), kind: "reschedule_accepted", lesson: today)
      assert_equal "accepted_move", told.sole.data["change"]
    end
  end

  test "a lesson Daniel sent Lisa for Chloe shows for Tom as waiting for Lisa, who alone can answer" do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 80_00)
    CoachStudent.create!(coach_profile: coach, learner: chloe, payer: lisa, joined_on: Date.new(2026, 12, 1))
    at_sample_time do
      link = LessonLinks::Create.new(coach, ActionController::Parameters.new(
        student: { learner_id: chloe.id, payer_id: lisa.id }, starts_at: "2026-12-17T08:00:00+08:00", duration_minutes: 60,
        place_chosen_by: "coach", location_name: "Kallang", court_booker: "student"
      ), now: Time.current).call
      sign_in(tom)
      get "/home"
      assert_select "section", text: /\AWaiting for Lisa\b.*Thu 17 Dec/m do
        assert_select "a[href=?]", "/l/#{link.display_code}"
      end
      assert_select "h2", text: "Waiting for you", count: 0
      get "/lessons"
      assert_select "a[href=?]", "/l/#{link.display_code}", text: /Waiting for Lisa/

      get "/l/#{link.display_code}"
      assert_select "h1", "Waiting for Lisa"
      assert_includes response.body, "Daniel sent this lesson to Lisa. Only Lisa can accept or decline it, because Lisa pays for it."
      assert_includes response.body, "Lisa books it"
      assert_select "main a, main button", text: /Accept|Decline|Sign out/, count: 0

      sign_out
      sign_in(lisa)
      get "/home"
      assert_select "h2", text: "Waiting for you"
      assert_select "h2", text: "Waiting for Lisa", count: 0
    end
  end

  test "a parent who has been removed finds nothing" do
    ParentLinks.remove(lisa, chloe, tom.id)
    at_sample_time do
      sign_in(tom)
      get "/home"
      assert_not_includes response.body, "for Chloe"
      get page
      assert_response :not_found
      get "#{page}/cancel"
      assert_response :not_found
      post "#{page}/cancel", params: { scope: "this_lesson" }
      assert_response :not_found
      post "#{page}/move", params: { times: [ "2026-12-13T09:00:00+08:00" ] }
      assert_response :not_found
      assert_equal "confirmed", dec_19.reload.status
    end
  end
end
