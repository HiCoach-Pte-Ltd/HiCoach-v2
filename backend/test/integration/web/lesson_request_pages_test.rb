require "test_helper"

# A student answers the coach's request to move a lesson, on the lesson's page (spec,
# "Rescheduling" and "Student side, 8 Dec 2026"). Lisa pays for Chloe's Saturday 11:00 am lessons
# with Daniel; it is Sat 12 Dec 2026, 8:45 am.
class WebLessonRequestPagesTest < ActionDispatch::IntegrationTest
  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)
  def coach = coach_profiles(:daniel)
  def today = lessons(:chloe_today)
  def page = "/home/lessons/#{today.id}"

  def sign_in_as_lisa
    post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/home" }
    assert_redirected_to "/home"
  end

  # Daniel asks to move today's lesson (or the weekly lesson from today).
  def daniel_proposes(*times, scope: "this_lesson", until_on: nil)
    Reschedules::Propose.new(coach, today, times: times, scope: scope, until_on: until_on, now: Time.current).call
  end

  test "one new time: the page shows it, with Accept and Decline" do
    at_sample_time do
      request = daniel_proposes(t("2026-12-13 09:00"))
      sign_in_as_lisa
      get page
      assert_response :ok
      assert_includes response.body, "Daniel asks to move this lesson"
      assert_includes response.body, "New time: Sun 13 Dec, 9:00 am."
      assert_includes response.body, "If you don&#39;t answer by Sat 12 Dec, 11:00 am, the lesson stays on Sat 12 Dec, 11:00 am."
      assert_includes response.body, "Moving a lesson is free."
      assert_includes response.body, %(action="#{page}/requests/#{request.id}/accept")
      assert_includes response.body, %(action="#{page}/requests/#{request.id}/decline")
    end
  end

  test "accepting moves the lesson and tells Daniel" do
    at_sample_time do
      request = daniel_proposes(t("2026-12-13 09:00"))
      sign_in_as_lisa
      post "#{page}/requests/#{request.id}/accept", params: { starts_at: "2026-12-13T09:00:00+08:00" }
      assert_redirected_to page
      follow_redirect!
      assert_equal [ t("2026-12-13 09:00"), "accepted", users(:lisa) ], [ today.reload.starts_at, request.reload.status, request.answered_by ]
      assert Notification.exists?(user: users(:daniel), kind: "reschedule_accepted", lesson: today)
      assert_includes response.body, "The lesson is now Sun 13 Dec, 9:00 am. Daniel has been told."
      assert_not_includes response.body, "Daniel asks to move this lesson"
    end
  end

  # Daniel is away on Sun 3 Jan only after he asked: the lesson would be on Sundays from 13 Dec.
  test "a weekly change that leaves out another week than the page said changes nothing, names it, and is accepted on the next press" do
    at_sample_time do
      request = daniel_proposes(t("2026-12-13 09:00"), scope: "all_later")
      sign_in_as_lisa
      get page
      shown = css_select("input[name=shown]").sole["value"]
      week = "No lesson in the week of Sat 2 Jan: Daniel isn&#39;t free at the new time."
      assert_not_includes response.body, week
      coach.coach_holidays.create!(starts_on: "2027-01-03", ends_on: "2027-01-03")

      post "#{page}/requests/#{request.id}/accept", params: { starts_at: "2026-12-13T09:00:00+08:00", shown: shown }
      follow_redirect!
      assert_includes response.body, "The weeks of this weekly lesson have changed, so nothing is done yet. Check them and press again."
      assert_includes response.body, week
      assert_equal [ t("2026-12-12 11:00"), "waiting", 0 ],
                   [ today.reload.starts_at, request.reload.status, request.reschedule_request_weeks.where(usual_starts_at: t("2027-01-02 11:00")).count ]

      post "#{page}/requests/#{request.id}/accept",
           params: { starts_at: "2026-12-13T09:00:00+08:00", shown: css_select("input[name=shown]").sole["value"] }
      assert_equal [ t("2026-12-13 09:00"), "accepted" ], [ today.reload.starts_at, request.reload.status ]
      assert_equal "skip", request.reschedule_request_weeks.find_by!(usual_starts_at: t("2027-01-02 11:00")).choice
    end
  end

  test "declining leaves the lesson where it is" do
    at_sample_time do
      request = daniel_proposes(t("2026-12-13 09:00"))
      sign_in_as_lisa
      post "#{page}/requests/#{request.id}/decline"
      follow_redirect!
      assert_equal [ t("2026-12-12 11:00"), "declined" ], [ today.reload.starts_at, request.reload.status ]
      assert_includes response.body, "The lesson stays on Sat 12 Dec, 11:00 am. Daniel has been told."
    end
  end

  test "tapping Accept or Decline twice gets the first one's answer, and Daniel is told once" do
    { "accept" => "The lesson is now Sun 13 Dec, 9:00 am.", "decline" => "The lesson stays on Sun 13 Dec, 9:00 am." }.each do |answer, line|
      at_sample_time do
        request = daniel_proposes(answer == "accept" ? t("2026-12-13 09:00") : t("2026-12-16 07:00"))
        sign_in_as_lisa
        2.times { post "#{page}/requests/#{request.id}/#{answer}" }
        follow_redirect!
        assert_includes response.body, line
        assert_select ".web-error", 0
      end
      assert_equal 1, Notification.where(kind: "reschedule_#{answer == 'accept' ? 'accepted' : 'declined'}", lesson: today).count
    end
  end

  test "the buttons that send an answer say what they are doing once pressed" do
    at_sample_time do
      daniel_proposes(t("2026-12-13 09:00"))
      sign_in_as_lisa
      get page
      assert_select "button[data-busy='Accepting…']", "Accept"
      assert_select "button[data-busy='Declining…']", "Decline"
      assert_select "script", /data-busy/
      get "#{page}/cancel", params: { scope: "this_lesson" }
      assert_select "button[data-busy='Cancelling…']", 1
    end
  end

  test "several times: Lisa picks one, and one that is taken can't be picked" do
    at_sample_time do
      request = daniel_proposes(t("2026-12-13 09:00"), t("2026-12-16 07:00"), t("2026-12-16 08:00"))
      # Someone else is booked for Wed 16 Dec 8:00 am before Lisa answers.
      create_confirmed(learner: :alex, starts_at: t("2026-12-16 08:00"), ends_at: t("2026-12-16 09:00"))
      sign_in_as_lisa
      get page
      assert_includes response.body, "Pick the time that suits you, or decline."
      assert_includes response.body, "Accept Sun 13 Dec, 9:00 am"
      assert_includes response.body, "Accept Wed 16 Dec, 7:00 am"
      assert_includes response.body, "Wed 16 Dec, 8:00 am: No longer free"
      assert_not_includes response.body, "Accept Wed 16 Dec, 8:00 am"

      post "#{page}/requests/#{request.id}/accept", params: { starts_at: "2026-12-16T08:00:00+08:00" }
      follow_redirect!
      assert_includes response.body, "That time is no longer free. Pick another of the times offered."
      assert_equal "waiting", request.reload.status

      post "#{page}/requests/#{request.id}/accept", params: { starts_at: "2026-12-16T07:00:00+08:00" }
      follow_redirect!
      assert_equal t("2026-12-16 07:00"), today.reload.starts_at
      assert_includes response.body, "The lesson is now Wed 16 Dec, 7:00 am. Daniel has been told."
    end
  end

  test "a change to the weekly lesson says what changes, and accepting it changes the series" do
    at_sample_time do
      request = daniel_proposes(t("2026-12-13 09:00"), scope: "all_later")
      sign_in_as_lisa
      get page
      assert_includes response.body, "Daniel asks to change the weekly lesson"
      assert_includes response.body, "From Sun 13 Dec, every Sun at 9:00 am."

      post "#{page}/requests/#{request.id}/accept", params: { starts_at: "2026-12-13T09:00:00+08:00" }
      follow_redirect!
      assert_equal "accepted", request.reload.status
      assert_equal t("2026-12-13 09:00"), today.reload.starts_at
      assert_equal t("2026-12-20 09:00"), lessons(:chloe_dec_19).reload.starts_at
      assert_includes response.body, "The weekly lesson is changed, starting Sun 13 Dec, 9:00 am. Daniel has been told."
    end
  end

  test "a request answered already goes back to the page with the reason" do
    at_sample_time do
      request = daniel_proposes(t("2026-12-13 09:00"))
      sign_in_as_lisa
      post "#{page}/requests/#{request.id}/decline"
      post "#{page}/requests/#{request.id}/accept"
      follow_redirect!
      assert_includes response.body, "That request isn&#39;t waiting for an answer any more."
      assert_equal t("2026-12-12 11:00"), today.reload.starts_at
    end
  end

  test "not found: someone else's lesson, a request Lisa made herself, a request of another lesson; signed out goes home" do
    at_sample_time do
      request = daniel_proposes(t("2026-12-13 09:00"))
      own = RescheduleRequest.create!(lesson: lessons(:chloe_dec_19), requested_by: users(:lisa), scope: "this_lesson",
                                      new_starts_at: t("2026-12-20 09:00"), new_ends_at: t("2026-12-20 10:00"))
      post "#{page}/requests/#{request.id}/accept"
      assert_redirected_to "/home"

      sign_in_as_lisa
      post "/home/lessons/#{lessons(:alex_next_sunday).id}/requests/#{reschedule_requests(:alex_moves_sunday).id}/accept"
      assert_response :not_found
      post "/home/lessons/#{lessons(:chloe_dec_19).id}/requests/#{own.id}/accept"
      assert_response :not_found
      post "/home/lessons/#{lessons(:chloe_dec_19).id}/requests/#{request.id}/accept"
      assert_response :not_found
      assert_equal %w[waiting waiting], [ request, own ].map { _1.reload.status }
    end
  end
end
