require "test_helper"

# The student's pages in a browser: a lesson link, signing in, confirming, and the booking page.
class WebLessonLinkPagesTest < ActionDispatch::IntegrationTest
  def coach = coach_profiles(:daniel)

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: coach, payer: users(:lisa), learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    params = ActionController::Parameters.new(
      student: { learner_id: learners(:chloe).id, payer_id: users(:lisa).id },
      starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false,
      place_chosen_by: "coach", location_name: "Condo court, East Coast", court_booker: "student", title: "Chloe's serve"
    )
    @link = LessonLinks::Create.new(coach, params, now: t("2026-12-12 08:45")).call
  end

  def path = "/l/#{@link.display_code}"
  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)

  test "the link page shows the lesson and the sign-in, and is kept private" do
    at_sample_time { get path }
    assert_response :ok
    assert_includes response.body, "Chloe&#39;s serve with Daniel Reyes"
    assert_includes response.body, "S$80"
    assert_includes response.body, "Sign in to confirm"
    assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
    assert_equal "strict-origin", response.headers["Referrer-Policy"]
  end

  test "the code reads the same in lower case and without the hyphen" do
    at_sample_time { get "/l/#{@link.code.downcase}" }
    assert_response :ok
  end

  test "a wrong code says the link isn't right" do
    at_sample_time { get "/l/AAAAA-BBBBB" }
    assert_response :not_found
    assert_includes response.body, "This link isn"
  end

  test "Lisa signs in with her password and confirms" do
    at_sample_time do
      post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: path }
      assert_redirected_to path
      get path
      assert_includes response.body, "Confirm lesson"
      assert_includes response.body, "Payment comes in a later update"

      post "#{path}/confirm"
      assert_redirected_to path
      get path
    end
    assert_includes response.body, "Your lesson is booked"
    assert_equal "confirmed", @link.lesson.reload.status
    assert_includes users(:lisa).reload.roles, "parent"
  end

  test "with payments on, Lisa needs a card before she can confirm" do
    with_payments do
      at_sample_time do
        post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: path }
        get path
        assert_includes response.body, "Add a card to confirm"
        assert_includes response.body, %(href="/account/card?return_to=#{path}")
        assert_not_includes response.body, "Confirm lesson"

        post "#{path}/confirm"
        assert_redirected_to path
        get path
      end
      assert_includes response.body, "Add a card before you confirm."
      assert_equal "waiting_for_student", @link.lesson.reload.status
    end
  end

  test "with payments on and a saved card, Lisa confirms and nothing is charged yet" do
    give_card(users(:lisa))
    with_payments do
      at_sample_time do
        post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: path }
        get path
        assert_includes response.body, "Paying with Visa ending 4242"
        assert_includes response.body, "Nothing is charged yet"
        assert_not_includes response.body, "Add a card to confirm"

        post "#{path}/confirm"
        get path
      end
      assert_includes response.body, "Your lesson is booked"
      assert_equal "confirmed", @link.lesson.reload.status
    end
  end

  test "an expired card counts as no card" do
    give_card(users(:lisa), expiry_month: 11, expiry_year: 2026)
    with_payments do
      at_sample_time do
        post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: path }
        get path
        assert_includes response.body, "Add a card to confirm"
        post "#{path}/confirm"
      end
      assert_equal "waiting_for_student", @link.lesson.reload.status
    end
  end

  test "a wrong password says so on the page" do
    at_sample_time do
      post "/auth/password", params: { email: users(:lisa).email, password: "wrong", return_to: path }
      follow_redirect!
    end
    assert_includes response.body, "Email or password is not right."
  end

  test "someone else signed in is told the link is for another account, and can't confirm" do
    at_sample_time do
      post "/auth/password", params: { email: users(:daniel_two).email, password: "correct-horse", return_to: path }
      get path
      assert_includes response.body, "This link is for another account"
      post "#{path}/confirm"
    end
    assert_equal "waiting_for_student", @link.lesson.reload.status
  end

  test "a return address on another site is ignored" do
    at_sample_time { post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "//evil.example" } }
    assert_redirected_to "/"
  end

  test "Google sign-in with a token that can't be verified is refused" do
    at_sample_time { post "/auth/google", params: { credential: "not-a-token" }, as: :json }
    assert_response :unprocessable_entity
    assert_equal "That sign-in didn't work. Try again.", response.parsed_body["error"]
  end

  test "the booking page shows the coach; an old address forwards to the new one" do
    get "/daniel-reyes"
    assert_response :ok
    assert_includes response.body, "Ask Daniel for a lesson link."

    Coach::BookingPage.new(coach).change!("coach-daniel")
    get "/daniel-reyes"
    assert_redirected_to "/coach-daniel"
    assert_response :moved_permanently

    get "/nobody-here"
    assert_response :not_found
  end
end
