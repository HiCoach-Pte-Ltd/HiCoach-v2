require "test_helper"

# The student's home in a browser, hicoach.app/home, and a lesson's own page (spec, "Student side,
# 8 Dec 2026").
class WebHomePagesTest < ActionDispatch::IntegrationTest
  def coach = coach_profiles(:daniel)
  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)

  def sign_in_as_lisa
    post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/home" }
    assert_redirected_to "/home"
  end

  test "signed out, the home asks to sign in and is kept private" do
    get "/home"
    assert_response :ok
    assert_includes response.body, "Sign in to see your lessons"
    assert_select "title", "Your lessons · HiCoach"
    assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
  end

  test "Lisa sees her next lesson, the lessons coming up and her coach" do
    at_sample_time do
      sign_in_as_lisa
      get "/home"
    end
    assert_response :ok
    assert_includes response.body, ">Hi Lisa</h1>"
    assert_select "title", "Home · HiCoach"
    assert_includes response.body, "Next lesson"
    # The next lesson's time block: today, at 11, for an hour.
    assert_includes response.body, %(<span class="web-agenda-day">Today</span>)
    assert_includes response.body, %(<span class="web-agenda-clock">11:00 am</span>)
    # Worded as the app words a lesson: the title, then whose it is on its own line.
    assert_includes response.body, %(<span class="web-agenda-title">Chloe&#39;s backhand with Daniel</span>)
    assert_includes response.body, "<span>Chloe</span>"
    assert_not_includes response.body, "for Chloe"
    assert_includes response.body, "Coming up"
    assert_includes response.body, %(<span class="web-agenda-day">Sat 19 Dec</span>)
    assert_includes response.body, "Your coach"
    assert_includes response.body, %(href="/chat/#{coach.slug}">Message</a>)
    assert_includes response.body, %(href="/#{coach.slug}">Book</a>)
    assert_includes response.body, %(href="/home/lessons/#{lessons(:chloe_today).id}")
    # The loose links under the home are gone: the tabs lead to Lessons and Account.
    assert_not_includes response.body, "Lesson history"
    assert_not_includes response.body, ">Your children"
  end

  test "a request Daniel declined is under Not booked, which says how long it stays" do
    at_sample_time do
      sign_in_as_lisa
      get "/home"
      assert_not_includes response.body, "Shown here for 7 days"

      [ Lesson, RecurringSeries ].each { _1.update_all(created_at: 1.day.ago) } # nothing newer is booked with Daniel
      asked = create_request(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-16 07:00"), ends_at: t("2026-12-16 08:00"), created_at: 1.minute.ago)
      Requests::DeclineBooking.new(coach, asked, now: Time.current).call
      get "/home"
      assert_select "h2:contains('Not booked') + p", "Shown here for 7 days, or until you next book with the same coach."
      assert_includes response.body, "Daniel couldn&#39;t take this time."
    end
  end

  test "Lessons leads to the lesson history, and a past lesson leads back to it" do
    get "/home/history"
    assert_includes response.body, "Sign in to see your past lessons."

    travel_to(t("2026-12-12 12:30")) do
      sign_in_as_lisa
      get "/lessons"
      assert_includes response.body, %(href="/home/history">History)
      get "/home/history"
      assert_response :ok
      assert_select "h2.web-section-label", "December"
      assert_includes response.body, "Sat 12 Dec, 11:00 am"
      assert_includes response.body, %(href="/home/lessons/#{lessons(:chloe_today).id}")
      assert_not_includes response.body, "Sat 19 Dec"
      # The app's words: what it was with whom, then whose lesson it was.
      assert_select "a.web-past .web-past-title", "Chloe's backhand with Daniel"
      assert_select "a.web-past .web-past-line", "Chloe"
      get "/home/lessons/#{lessons(:chloe_today).id}"
      assert_select "a.web-head-back[href='/home/history']", "Lesson history"
      get "/home/lessons/#{lessons(:chloe_dec_19).id}"
      assert_select "a.web-head-back[href='/lessons']", "Lessons"
    end
  end

  test "a lesson's page shows the booking details and the notes" do
    at_sample_time do
      sign_in_as_lisa
      get "/home/lessons/#{lessons(:chloe_today).id}"
    end
    assert_response :ok
    assert_includes response.body, "Booked"
    assert_select ".web-head-what", "Chloe's backhand with Daniel"
    assert_select "title", "Lesson with Daniel Reyes · HiCoach" # no child's name in what a browser shares
    assert_includes response.body, "Condo court, East Coast"
    assert_includes response.body, "You book it"
    assert_includes response.body, "Every Saturday"
    # Lisa's credit pays for it, and the page says so.
    assert_select ".web-fact", text: /Price\s*1 h of credit/
    assert_includes response.body, "Two-handed backhand today. Bring water."
    assert_includes response.body, "Chloe has school team trials in January."
    assert_not_includes response.body, "tell the guard"
  end

  test "a lesson with no note of its own shows the one from the previous lesson, with its date" do
    lessons(:chloe_today).update!(coach_private_note: "Only for Daniel.")
    at_sample_time do
      sign_in_as_lisa
      get "/home/lessons/#{lessons(:chloe_dec_19).id}"
    end
    assert_response :ok
    assert_includes response.body, "From Daniel · previous lesson, Sat 12 Dec"
    assert_includes response.body, "Two-handed backhand today. Bring water."
    assert_not_includes response.body, "Only for Daniel."
  end

  test "a lesson's page has no Message and no way to the coach's page once the coach's account is switched off" do
    users(:daniel).update_columns(switched_off_at: Time.current)
    at_sample_time do
      sign_in_as_lisa
      get "/home/lessons/#{lessons(:chloe_dec_19).id}"
    end
    assert_response :ok
    assert_select "a[href^='/chat/']", count: 0
    assert_select "a[href='/daniel-reyes']", count: 0
  end

  test "a lesson's page opens as the app's lesson screen: the time, the chip, whose it is, then its buttons" do
    at_sample_time do
      sign_in_as_lisa
      get "/home/lessons/#{lessons(:chloe_dec_19).id}"
    end
    assert_response :ok
    assert_select "header.web-head h1", "Sat 19 Dec, 11:00 am"
    assert_select "header.web-head .web-chip.web-chip-booked", "Booked"
    assert_select "header.web-head .web-head-about", /Tennis with Daniel\s*Chloe, 1 h/
    # Message first, the destructive one last and marked as such; together they are named.
    actions = css_select(".web-actions[role=group][aria-label='Change this lesson'] a.web-action")
    assert_equal [ "Message Daniel", "Daniel's page", "Move lesson", "Cancel lesson" ], actions.map { _1.text.squish }
    assert_equal "/daniel-reyes", actions[1]["href"]
    assert_includes actions.last["class"], "web-action-danger"
    # The app's drawings: a circled tick for booked, a circled cross to cancel.
    assert_select ".web-chip-booked path[d='#{IconsHelper::ICONS[:check_circle]}']"
    assert_select ".web-action-danger path[d='#{IconsHelper::ICONS[:cancel]}']"
    # The top already says when, how long and for whom, so the rows don't say it again.
    labels = css_select(".web-facts dt").map { _1.text.strip }
    assert_includes labels, "Place"
    assert_empty labels & %w[When Length For]
  end

  test "a lesson someone else pays for isn't found" do
    at_sample_time do
      sign_in_as_lisa
      get "/home/lessons/#{lessons(:marcus_today).id}"
    end
    assert_response :not_found
    assert_select "h1", "This lesson isn't one of yours"
    assert_select "p", "If it was booked with another account, sign in with that one."
    assert_select "a.web-button", text: "Go to your lessons"
  end

  test "signed out, a lesson's page goes to the home" do
    get "/home/lessons/#{lessons(:chloe_today).id}"
    assert_redirected_to student_home_page_path(return_to: request.path)
  end

  # A lesson's link in Lisa's calendar, tapped in a browser where she isn't signed in.
  test "signing in from a lesson's link goes on to the lesson, also after a wrong password" do
    page = "/home/lessons/#{lessons(:chloe_today).id}"
    get page
    follow_redirect!
    assert_select "form[action='/auth/password'] input[name=return_to][value=?]", page

    post "/auth/password", params: { email: users(:lisa).email, password: "not-her-password", return_to: page }
    2.times { follow_redirect! }
    assert_select "p#sign-in-error", "Email or password is not right."

    post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: page }
    assert_redirected_to page
    follow_redirect!
    assert_response :ok

    users(:lisa).update_columns(switched_off_at: Time.current)
    get page
    follow_redirect!
    assert_select "p#sign-in-error", /switched off/
  end

  test "Home goes on only to an address on this site" do
    get "/home", params: { return_to: "//elsewhere.example/home" }
    assert_select "form[action='/auth/password'] input[name=return_to][value='/home']"
  end

  test "no coach can take home as a booking page name" do
    assert_includes Coach::BookingPage::RESERVED, "home"
  end
end
