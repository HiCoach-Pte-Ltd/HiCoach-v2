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

  test "dates that are refused come back with only the ones ticked still ticked, and so does the review" do
    own = Learner.create!(user: lisa, name: lisa.name)
    ticked = -> { css_select(".web-who input[checked]").map { _1["value"] } }
    at_sample_time do
      sign_in_as_lisa
      get "#{PATH}/review", params: { starts_on: "2026-12-20", ends_on: "2026-12-19", learner_ids: [ own.id ] }
      follow_redirect!
      assert_equal [ own.id ], ticked.call

      get "#{PATH}/review", params: { starts_on: "2027-01-10", ends_on: "2027-01-10", learner_ids: [ chloe.id ] }
      sent = css_select("form.web-sheet input[type=hidden]").reject { _1["name"] == "authenticity_token" }.map { [ _1["name"], _1["value"] ] }
      # Booked since the review was opened, so it asks again, about the same people.
      create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2027-01-10 07:00"), ends_at: t("2027-01-10 08:00"))
      post PATH, params: URI.encode_www_form(sent)
      follow_redirect!
      assert_select ".web-cost-when", "Sun 10 Jan, 7:00 am with Daniel, for Chloe"
      assert_select "form.web-sheet input[name='learner_ids[]']", 1 do |inputs|
        assert_equal chloe.id, inputs.sole["value"]
      end
    end
  end

  test "a late cancellation stands out from one that costs nothing, and dates longer than a month are asked about" do
    warned = "This holiday is more than 1 month long (41 days). Is that right?"
    at_sample_time do
      sign_in_as_lisa
      get "#{PATH}/review", params: { starts_on: "2026-12-12", ends_on: "2026-12-19" }
      assert_equal [ [ "Sat 12 Dec, 11:00 am with Daniel, for Chloe", true ], [ "Sat 19 Dec, 11:00 am with Daniel, for Chloe", false ] ],
                   css_select(".web-cost-rows li").map { [ _1.at_css(".web-cost-when").text, _1.at_css(".web-cost-charged").present? ] }
      assert_select ".web-alert", 0
      get "#{PATH}/review", params: { starts_on: "2026-12-19", ends_on: "2027-01-28" }
      assert_select ".web-alert p", warned
      post PATH, params: { starts_on: "2026-12-19", ends_on: "2026-12-20" }
      get "#{PATH}/#{StudentHoliday.sole.id}/change", params: { starts_on: "2026-12-19", ends_on: "2027-01-28" }
      assert_select ".web-alert p", warned
    end
  end

  test "with two coaches both have been told" do
    at_sample_time do
      sign_in_as_lisa
      create_confirmed(learner: :chloe, payer: lisa, coach_profile: coach_profiles(:mei), starts_at: t("2026-12-20 07:00"), ends_at: t("2026-12-20 08:00"))
      post PATH, params: { starts_on: "2026-12-19", ends_on: "2026-12-20" }
      follow_redirect!
    end
    assert_select ".web-notice", /Daniel and Mei have been told\.|Mei and Daniel have been told\./
  end

  test "the review lists classes and lessons by day, says that a paid month isn't refunded, and that a lesson of the old app stays cancelled" do
    CoachSport.find_or_create_by!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis)) { _1.hourly_rate_cents = 8000 }
    lessons(:chloe_dec_19).update!(paid_in_old_app: true, reserved_credit_minutes: 0)
    at_sample_time do
      details = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 4,
                  min_students: 1, title: "Beginners' clinic", repeats: false, rates: (1..4).map { { students: _1, hourly_rate_cents: 5000 } } }
      group_class = GroupClasses::Create.new(coach_profiles(:daniel), ActionController::Parameters.new(details), now: Time.current).call
      GroupClasses::Join.new(group_class, lisa, now: Time.current, child_names: [ "Chloe" ]).call
      group_class.places.sole.update_columns(monthly: true)
      sign_in_as_lisa
      get "#{PATH}/review", params: { starts_on: "2026-12-14", ends_on: "2026-12-19" }
    end
    assert_equal [ "Beginners' clinic, Wed 16 Dec, 8:00 am", "Sat 19 Dec, 11:00 am with Daniel, for Chloe" ], css_select(".web-cost-when").map(&:text)
    rows = css_select(".web-cost-rows li").map { _1.text.squish }
    assert_includes rows.first, "Chloe's place is given up. It isn't refunded, because the month is paid for."
    assert_includes rows.last, "The lesson stays cancelled, even if the holiday is removed."
  end

  test "a child taken off the list on another device as the holiday is set: the page says so about the child" do
    at_sample_time do
      sign_in_as_lisa
      gone = ->(*, **) { raise ActiveRecord::RecordNotFound.new("gone", "Learner") }
      StudentHolidays::Set.stub(:new, gone) { post PATH, params: { starts_on: "2026-12-14", ends_on: "2026-12-19", learner_ids: [ chloe.id ] } }
      follow_redirect!
    end
    assert_select ".web-notice", "That child isn't on your list."
  end
end
