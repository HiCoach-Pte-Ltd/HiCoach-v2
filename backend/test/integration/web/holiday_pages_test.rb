require "test_helper"

# A student sets a holiday in a browser, hicoach.app/account/holidays (spec, "Student holidays", 9
# Dec 2026). Sat 12 Dec 2026, 8:45 am: Lisa pays for her daughter Chloe's Saturday 11:00 am lessons
# with Daniel: today, Sat 19 Dec and Sat 2 Jan are made, Sat 26 Dec is skipped for Daniel's own
# holiday, and Sat 9 Jan isn't made yet.
class WebHolidayPagesTest < ActionDispatch::IntegrationTest
  PATH = "/account/holidays".freeze

  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)
  def lisa = users(:lisa)
  def chloe = learners(:chloe)
  def dec_19 = lessons(:chloe_dec_19)

  def sign_in_as_lisa
    post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: PATH }
    assert_redirected_to PATH
  end

  test "signed out, the page asks to sign in, and nothing can be set" do
    get PATH
    assert_response :ok
    assert_select ".web-head-line", "Sign in to tell your coaches when you're away."
    get "#{PATH}/review", params: { starts_on: "2026-12-19", ends_on: "2027-01-09" }
    assert_redirected_to PATH
    assert_no_difference("StudentHoliday.count") { post PATH, params: { starts_on: "2026-12-19", ends_on: "2027-01-09" } }
    assert_redirected_to PATH
  end

  test "the Account tab links to Holidays, and the page has the form" do
    at_sample_time do
      sign_in_as_lisa
      get "/account"
      assert_includes response.body, %(href="/account/holidays")
      get PATH
    end
    assert_response :ok
    assert_includes response.body, "No holidays set"
    assert_includes response.body, "Add a holiday"
    assert_select ".web-empty a", false
    assert_includes response.body, %(type="date" name="starts_on" min="2026-12-12")
    assert_includes response.body, %(type="date" name="ends_on" min="2026-12-12")
    assert_includes response.body, "See what it changes"
    # Lisa has no lessons of her own, so there is nobody to choose between.
    assert_not_includes response.body, "Who is away?"
  end

  test "someone with nobody to set one for is told why, with the way to find a coach" do
    at_sample_time do
      post "/auth/password", params: { email: users(:daniel).email, password: "correct-horse", return_to: PATH }
      get PATH
    end
    assert_select ".web-empty-text", "A holiday is for lessons you have booked. Book a lesson first."
    assert_select ".web-empty a[href='/explore']", "Find a coach"
    assert_not_includes response.body, "Add a holiday"
  end

  test "the review says what the holiday changes before anything is set" do
    at_sample_time do
      sign_in_as_lisa
      assert_no_difference([ "StudentHoliday.count", "Cancellation.count" ]) do
        get "#{PATH}/review", params: { starts_on: "2026-12-19", ends_on: "2027-01-09" }
      end
    end
    assert_response :ok
    assert_includes response.body, "Holiday, Sat 19 Dec – Sat 9 Jan"
    assert_includes response.body, "Away: Chloe."
    assert_includes response.body, "Sat 19 Dec, 11:00 am with Daniel, for Chloe"
    assert_includes response.body, "Cancelled. Nothing is charged."
    assert_includes response.body, "Sat 2 Jan, 11:00 am with Daniel, for Chloe"
    assert_includes response.body, "Sat 9 Jan, 11:00 am with Daniel, for Chloe"
    assert_includes response.body, "No lesson that week."
    assert_includes response.body, "Chloe&#39;s weekly lesson with Daniel starts again on Sat 16 Jan."
    assert_includes response.body, "Daniel is told."
    assert_includes response.body, "Set holiday"
    assert_includes response.body, %(value="2026-12-19")
    assert_includes response.body, %(value="2027-01-09")
    assert_not_includes response.body, "Sat 26 Dec"
  end

  test "a holiday that starts today says what the late cancellation costs" do
    at_sample_time do
      sign_in_as_lisa
      get "#{PATH}/review", params: { starts_on: "2026-12-12", ends_on: "2026-12-13" }
    end
    assert_includes response.body, "Holiday, Sat 12 – Sun 13 Dec"
    assert_includes response.body, "Cancelled. It&#39;s less than 24 hours before the lesson, so your 1 h of credit for the lesson is used and doesn&#39;t come back."
  end

  test "dates with nothing booked say so" do
    at_sample_time do
      sign_in_as_lisa
      get "#{PATH}/review", params: { starts_on: "2026-12-21", ends_on: "2026-12-21" }
    end
    assert_includes response.body, "Holiday, Mon 21 Dec"
    assert_includes response.body, "Nothing is booked in those dates. No weekly lessons will be made in them."
    assert_not_includes response.body, "is told."
  end

  test "setting the holiday: the lessons are cancelled, the page lists it and the lesson's page says why" do
    at_sample_time do
      sign_in_as_lisa
      post PATH, params: { starts_on: "2026-12-19", ends_on: "2027-01-09" }
      assert_redirected_to PATH
      follow_redirect!
      assert_includes response.body, "Your holiday, Sat 19 Dec – Sat 9 Jan, is set. Daniel has been told."
      assert_includes response.body, "Chloe</span>"
      assert_not_includes response.body, "No holidays set"
      holiday = StudentHoliday.sole
      assert_equal [ chloe, lisa ], [ holiday.learner, holiday.set_by ]
      assert_equal "cancelled", dec_19.reload.status

      get "/home/lessons/#{dec_19.id}"
      assert_includes response.body, "This lesson was cancelled for Chloe&#39;s holiday, Sat 19 Dec – Sat 9 Jan. Nothing is charged."

      post PATH, params: { starts_on: "2027-01-01", ends_on: "2027-01-03" }
      # Back to the form, which is under the list.
      assert_redirected_to "#{PATH}#add-holiday"
      follow_redirect!
      assert_select "section #add-holiday"
      assert_includes response.body, "Chloe already has a holiday in those dates."
      assert_equal 1, StudentHoliday.count
    end
  end

  test "dates that can't be a holiday go back to the form with the reason, and what was typed" do
    at_sample_time do
      sign_in_as_lisa
      get "#{PATH}/review", params: { starts_on: "2026-12-20", ends_on: "2026-12-19" }
      assert_redirected_to "#{PATH}#add-holiday"
      follow_redirect!
      assert_includes response.body, "Pick a first and last day that are today or later, with the last day not before the first."
      assert_includes response.body, %(value="2026-12-20")
      get "#{PATH}/review", params: { starts_on: "next week", ends_on: "" }
      assert_redirected_to "#{PATH}#add-holiday"
      post PATH, params: { starts_on: "2026-12-01", ends_on: "2026-12-19" }
      assert_redirected_to "#{PATH}#add-holiday"
      assert_equal 0, StudentHoliday.count
    end
  end

  test "with no holiday, the page says so and what to do; a refusal is tied to the dates" do
    at_sample_time do
      sign_in_as_lisa
      get PATH
      assert_select ".web-empty", text: /Away soon\? Add the first and last day below/
      get "#{PATH}/review", params: { starts_on: "2026-12-20", ends_on: "2026-12-19" }
      follow_redirect!
    end
    assert_select "#new-holiday-starts[aria-invalid=true][aria-describedby=new-holiday-error]"
    assert_select "#new-holiday-ends[aria-describedby=new-holiday-error][value='2026-12-19']"
    assert_select "#new-holiday-error", /Pick a first and last day/
  end

  test "a parent with lessons of their own ticks who is away" do
    own = Learner.create!(user: lisa, name: lisa.name)
    at_sample_time do
      sign_in_as_lisa
      get PATH
      assert_includes response.body, "Who is away?"
      assert_includes response.body, %(name="learner_ids[]" value="#{own.id}" checked)
      assert_includes response.body, %(name="learner_ids[]" value="#{chloe.id}" checked)

      get "#{PATH}/review", params: { starts_on: "2026-12-19", ends_on: "2026-12-20", learner_ids: [ own.id, chloe.id ] }
      assert_includes response.body, "Away: you and Chloe."
      get "#{PATH}/review", params: { starts_on: "2026-12-19", ends_on: "2026-12-20" }
      assert_redirected_to "#{PATH}#add-holiday"
      follow_redirect!
      assert_includes response.body, "Tick who is away."
      assert_select "fieldset.web-who[aria-describedby=new-holiday-who-error]"
      assert_select "#new-holiday-who-error", "Tick who is away."

      post PATH, params: { starts_on: "2026-12-19", ends_on: "2026-12-20", learner_ids: [ chloe.id ] }
      assert_redirected_to PATH
      assert_equal [ chloe ], StudentHoliday.all.map(&:learner)
      # Someone else's learner can't be put on holiday.
      post PATH, params: { starts_on: "2026-12-22", ends_on: "2026-12-23", learner_ids: [ learners(:alex).id ] }
      assert_equal 1, StudentHoliday.count
    end
  end
end
