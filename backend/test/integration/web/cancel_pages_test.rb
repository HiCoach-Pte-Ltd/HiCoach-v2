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
    assert_includes response.body, "Chloe&#39;s Saturday 11:00 am lessons with Daniel stop"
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
      assert_not_includes response.body, "gave credit back"
      Waivers::Set.new(coach_profiles(:daniel), today, minutes: 30, now: Time.current).call
      get "/home/lessons/#{today.id}"
    end
    assert_includes response.body, "You cancelled this lesson on Sat 12 Dec. It was a late cancellation, so the lesson is charged. " \
                                   "Daniel gave credit back: 0.5 credits refunded, 0.5 left."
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

  test "ending the weekly lesson from its last lesson made says it has stopped too" do
    last = lessons(:chloe_jan_2)
    at_sample_time do
      sign_in_as_lisa
      post "/home/lessons/#{last.id}/cancel", params: { scope: "all_later" }
      follow_redirect!
    end
    assert_equal "cancelled", recurring_series(:chloe_saturdays).reload.status
    assert_includes response.body, "The lesson is cancelled, and the weekly lesson has stopped. Daniel has been told."
  end

  test "a lesson that can't be cancelled any more goes back to its page with the reason" do
    at_sample_time do
      sign_in_as_lisa
      Lessons::CancelByCoach.new(coach_profiles(:daniel), dec_19, reason: "other", scope: "this_lesson", note: "Away", now: Time.current).call
      get "/home/lessons/#{dec_19.id}/cancel"
      assert_redirected_to "/home/lessons/#{dec_19.id}"
      post "/home/lessons/#{dec_19.id}/cancel", params: { scope: "this_lesson" }
      follow_redirect!
    end
    assert_includes response.body, "This lesson is already cancelled."
    assert_equal 1, Cancellation.where(lesson: dec_19).count
  end

  test "a second tap on Cancel gets the first one's answer, and Daniel is told once" do
    at_sample_time do
      sign_in_as_lisa
      2.times { post "/home/lessons/#{dec_19.id}/cancel", params: { scope: "this_lesson", shown_cost: "0-0-0" } }
      follow_redirect!
      assert_includes response.body, "The lesson is cancelled. Daniel has been told."
      assert_select ".web-error", 0
    end
    travel_to(t("2026-12-12 08:50")) do
      2.times { post "/home/lessons/#{today.id}/cancel", params: { scope: "all_later" } }
      follow_redirect!
      assert_includes response.body, "2 lessons are cancelled, and the weekly lesson has stopped. Daniel has been told."
      assert_select ".web-error", 0
    end
    assert_equal 2, Notification.where(kind: "lesson_cancelled_by_student").count
  end

  test "when the free time ran out while the page was open, nothing is cancelled and the page says the new cost" do
    %w[this_lesson all_later].each do |scope|
      sent = nil
      travel_to(t("2026-12-18 10:59")) do
        sign_in_as_lisa
        get "/home/lessons/#{dec_19.id}/cancel", params: { scope: scope }
        assert_includes response.body, "Nothing is charged."
        sent = css_select("input[name=shown_cost]").first["value"]
      end
      travel_to(t("2026-12-18 11:01")) do
        assert_no_difference([ "Cancellation.count", "Notification.count" ]) do
          post "/home/lessons/#{dec_19.id}/cancel", params: { scope: scope, note: "Exam that day", shown_cost: sent }
        end
        assert_redirected_to "/home/lessons/#{dec_19.id}/cancel?scope=#{scope}"
        follow_redirect!
        assert_select ".web-error", "What cancelling costs has changed, so nothing is cancelled yet. Check it and press again."
        assert_includes response.body, "It&#39;s less than 24 hours before the lesson, so your 1 h of credit for the lesson is used"
        assert_select "textarea[name=note]", "Exam that day"
        sent = css_select("input[name=shown_cost]").first["value"]
      end
      next unless scope == "all_later"

      travel_to(t("2026-12-18 11:02")) { post "/home/lessons/#{dec_19.id}/cancel", params: { scope: scope, shown_cost: sent } }
      assert dec_19.reload.cancellation.charged?
    end
  end

  test "a word HiCoach doesn't allow in the note: nothing is cancelled, and the same page has the note to change" do
    words, ENV["BLOCKED_WORDS"] = ENV["BLOCKED_WORDS"], "rascal"
    at_sample_time do
      sign_in_as_lisa
      post "/home/lessons/#{dec_19.id}/cancel", params: { scope: "all_later", note: "Off to camp, you rascal." }
      follow_redirect!
      assert_select ".web-error[role=alert]", /rascal/
      assert_select "h1", "Cancel every lesson from Sat 19 Dec?"
      assert_select "textarea[name=note]", "Off to camp, you rascal."
      assert_equal "confirmed", dec_19.reload.status
    end
  ensure
    ENV["BLOCKED_WORDS"] = words
  end

  test "a late cancel takes from the card what the page said, once, however often Cancel is pressed" do
    lisa = users(:lisa)
    give_card(lisa)
    costs = [ [ {}, 8000 ], [ { surcharge_cents: 3000, surcharge_km: 5 }, 8000 ],
              [ { surcharge_cents: 3000, surcharge_km: 5, surcharge_when_no_trip: true }, 11_000 ] ]
    with_payments do |fake|
      costs.each.with_index(1) do |(distance, cents), nth|
        starts_at = t("2026-12-14 10:00") + nth.days
        booked = create_confirmed(learner: :chloe, payer: lisa, starts_at: starts_at, ends_at: starts_at + 1.hour, **distance)
        Payments::PlaceHold.new(booked, now: t("2026-12-12 08:45")).call
        travel_to(starts_at - 2.hours) do
          sign_in_as_lisa
          get "/home/lessons/#{booked.id}/cancel"
          assert_includes response.body, "so you pay #{Copy.money(cents)} and get no credit."
          sent = css_select("input[name=shown_cost]").first["value"]
          2.times { post "/home/lessons/#{booked.id}/cancel", params: { scope: "this_lesson", shown_cost: sent } }
          assert_nil flash[:error]
        end
        2.times { |minutes| travel_to(booked.ends_at + minutes.minutes) { CardChargesJob.perform_now } }
        assert_equal [ "charged", cents ], [ booked.card_payments.sole.status, booked.card_payments.sole.charged_cents ]
        assert_equal nth, fake.captured.size
      end
    end
  end

  test "a late cancel of a lesson a promo code paid for in full says they pay nothing" do
    lisa = users(:lisa)
    give_card(lisa)
    code = PromoCode.create!(code: "FREE100", coach_profile: coach_profiles(:daniel), percent_off: 100)
    starts_at = t("2026-12-15 10:00")
    booked = create_confirmed(learner: :chloe, payer: lisa, starts_at: starts_at, ends_at: starts_at + 1.hour, promo_code: code)
    with_payments do
      travel_to(starts_at - 2.hours) do
        sign_in_as_lisa
        get "/home/lessons/#{booked.id}/cancel"
        assert_includes response.body, "so you pay nothing and get no credit."
      end
    end
  end

  test "once a weekly lesson has moved to another day for good, its page and the page that ends it say the new day" do
    at_sample_time do
      request = Reschedules::Propose.new(coach_profiles(:daniel), dec_19, starts_at: t("2026-12-17 19:00"), scope: "all_later", now: Time.current).call
      Reschedules::Answer.new(request, by: users(:lisa), accept: true, now: Time.current).call
      sign_in_as_lisa
      get "/home/lessons/#{dec_19.id}"
      assert_select "h1", /Thu 17 Dec, 7:00 pm/
      assert_includes response.body, "Every Thursday"
      assert_not_includes response.body, "Every Saturday"
      get "/home/lessons/#{dec_19.id}/cancel", params: { scope: "all_later" }
      assert_includes response.body, "Chloe&#39;s Thursday 7:00 pm lessons with Daniel stop"
    end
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
