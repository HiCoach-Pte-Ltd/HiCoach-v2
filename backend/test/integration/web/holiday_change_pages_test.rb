require "test_helper"

# A student removes a holiday, or changes its dates, in a browser (spec, "Student holidays and
# skipped weeks", 9 Dec 2026). Sat 12 Dec 2026, 8:45 am: Lisa pays for her daughter Chloe's
# Saturday 11:00 am lessons with Daniel: today, Sat 19 Dec and Sat 2 Jan are made, Sat 26 Dec is
# skipped for Daniel's own holiday, and Sat 9 Jan isn't made yet. Lisa has set Chloe's holiday,
# Sat 19 Dec to Sat 9 Jan.
class WebHolidayChangePagesTest < ActionDispatch::IntegrationTest
  PATH = "/account/holidays".freeze

  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)
  def lisa = users(:lisa)
  def chloe = learners(:chloe)
  def dec_19 = lessons(:chloe_dec_19)
  def jan_2 = lessons(:chloe_jan_2)

  def sign_in_as_lisa
    post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: PATH }
    assert_redirected_to PATH
  end

  # Signed in as Lisa, with Chloe's holiday set.
  def with_holiday
    at_sample_time do
      sign_in_as_lisa
      post PATH, params: { starts_on: "2026-12-19", ends_on: "2027-01-09" }
      yield StudentHoliday.sole
    end
  end

  test "each holiday can be changed or removed from the list" do
    with_holiday do |holiday|
      get PATH
      assert_includes response.body, "Change dates"
      assert_includes response.body, %(action="#{PATH}/#{holiday.id}/change")
      assert_includes response.body, %(name="starts_on" required value="2026-12-19")
      assert_includes response.body, %(name="ends_on" min="2026-12-12" required value="2027-01-09")
      assert_includes response.body, %(href="#{PATH}/#{holiday.id}/remove">Remove holiday)
    end
  end

  test "a holiday Daniel set for Chloe can be removed too, and Daniel is told" do
    at_sample_time do
      holiday = StudentHolidays::Set.new(users(:daniel), learners: [ chloe ], starts_on: Date.new(2026, 12, 19), ends_on: Date.new(2027, 1, 9),
                                         now: Time.current, coach: coach_profiles(:daniel)).call.sole
      sign_in_as_lisa
      get PATH
      assert_includes response.body, "Set by Daniel Reyes, for lessons with Daniel only."
      assert_includes response.body, %(href="#{PATH}/#{holiday.id}/remove">Remove holiday)
      get "#{PATH}/#{holiday.id}/remove"
      assert_includes response.body, "Daniel is told."
      post "#{PATH}/#{holiday.id}/remove"
      assert_redirected_to PATH
      assert_not StudentHoliday.exists?(holiday.id)
      assert_equal "confirmed", dec_19.reload.status
      assert_equal [ users(:daniel) ], Notification.where(kind: "student_holiday_removed").map(&:user)
    end
  end

  test "removing asks first, and says which lessons come back" do
    with_holiday do |holiday|
      assert_no_difference([ "StudentHoliday.count", "Cancellation.count", "Notification.count" ]) do
        get "#{PATH}/#{holiday.id}/remove"
      end
      assert_response :ok
      assert_includes response.body, "Remove Chloe&#39;s holiday?"
      assert_includes response.body, "Sat 19 Dec – Sat 9 Jan."
      assert_includes response.body, "Sat 19 Dec, 11:00 am with Daniel, for Chloe"
      assert_includes response.body, "Sat 2 Jan, 11:00 am with Daniel, for Chloe"
      assert_includes response.body, "Sat 9 Jan, 11:00 am with Daniel, for Chloe"
      assert_includes response.body, "Back on."
      assert_includes response.body, "Daniel is told."
      assert_includes response.body, "Keep the holiday as it is"
      assert_not_includes response.body, %(name="starts_on")
      assert_equal "cancelled", dec_19.reload.status
    end
  end

  test "removing it books the lessons again and takes it off the list" do
    with_holiday do |holiday|
      post "#{PATH}/#{holiday.id}/remove"
      assert_redirected_to PATH
      follow_redirect!
      assert_includes response.body, "The holiday is removed. 3 weekly lessons are back on. Daniel has been told."
      assert_includes response.body, "No holidays set"
      assert_equal 0, StudentHoliday.count
      assert_equal %w[confirmed confirmed], [ dec_19.reload.status, jan_2.reload.status ]
      assert Notification.exists?(user: users(:daniel), kind: "student_holiday_removed")

      get "/home/lessons/#{dec_19.id}"
      assert_not_includes response.body, "This lesson was cancelled"
    end
  end

  test "a question left open while the other parent changes the dates does nothing, and says the dates there are now" do
    with_holiday do |holiday|
      get "#{PATH}/#{holiday.id}/remove"
      seen = css_select("input[name^=seen_]").to_h { [ _1["name"], _1["value"] ] }
      assert_equal({ "seen_starts_on" => "2026-12-19", "seen_ends_on" => "2027-01-09" }, seen)
      StudentHolidays::Change.new(holiday, by: users(:lisa), now: Time.current, dates: [ Date.new(2026, 12, 19), Date.new(2026, 12, 26) ]).call

      assert_no_changes -> { [ holiday.reload.ends_on, dec_19.reload.status, jan_2.reload.status ] } do
        post "#{PATH}/#{holiday.id}/remove", params: seen
        post "#{PATH}/#{holiday.id}/change", params: { starts_on: "2026-12-20", ends_on: "2026-12-21", **seen }
      end
      follow_redirect!
      assert_includes response.body, "Nothing was done: somebody changed this, after you opened it. The dates now: Sat 19 – Sat 26 Dec."

      post "#{PATH}/#{holiday.id}/remove", params: { seen_starts_on: "2026-12-19", seen_ends_on: "2026-12-26" }
      assert_not StudentHoliday.exists?(holiday.id)
    end
  end

  test "a review left open: what it would do by now isn't what it said, so it is asked again with the reason, and nothing is done" do
    changed = "What happens to your lessons has changed, so nothing is done yet. Check it and press again."
    fields = -> { css_select("form.web-sheet input[type=hidden]").reject { _1["name"] == "authenticity_token" }.map { [ _1["name"], _1["value"] ] } }
    ask_again = lambda do |path, date, said|
      old = fields.call
      create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("#{date} 07:00"), ends_at: t("#{date} 08:00"))
      assert_no_difference([ "Cancellation.count", "StudentHoliday.count" ]) { post path, params: URI.encode_www_form(old) }
      follow_redirect!
      assert_select ".web-error", changed
      assert_select ".web-detail", /#{said}, 7:00 am with Daniel/
      post path, params: URI.encode_www_form(fields.call)
      assert_redirected_to PATH
    end

    with_holiday do |holiday|
      get "#{PATH}/#{holiday.id}/change", params: { starts_on: "2026-12-19", ends_on: "2027-01-11" }
      ask_again.call("#{PATH}/#{holiday.id}/change", "2027-01-11", "Mon 11 Jan")
      assert_equal Date.new(2027, 1, 11), holiday.reload.ends_on
      holiday.destroy!

      get "#{PATH}/review", params: { starts_on: "2027-01-10", ends_on: "2027-01-10", learner_ids: [ holiday.learner_id ] }
      ask_again.call(PATH, "2027-01-10", "Sun 10 Jan")
      assert_equal Date.new(2027, 1, 10), StudentHoliday.sole.starts_on
    end
  end

  test "a lesson that stays cancelled says why" do
    with_holiday do |holiday|
      create_confirmed(learner: :marcus, starts_at: t("2027-01-02 11:00"), ends_at: t("2027-01-02 12:00"))
      get "#{PATH}/#{holiday.id}/remove"
      assert_includes response.body, "Stays cancelled: Daniel has given this time to someone else."
      post "#{PATH}/#{holiday.id}/remove"
      follow_redirect!
      assert_includes response.body, "The holiday is removed. 2 weekly lessons are back on. Daniel has been told."
      assert_equal "cancelled", jan_2.reload.status
    end
  end

  test "changing the dates asks first, then brings back the weeks left out" do
    with_holiday do |holiday|
      get "#{PATH}/#{holiday.id}/change", params: { starts_on: "2026-12-19", ends_on: "2026-12-26" }
      assert_response :ok
      assert_includes response.body, "Change Chloe&#39;s holiday?"
      assert_includes response.body, "From Sat 19 Dec – Sat 9 Jan to Sat 19 – Sat 26 Dec."
      assert_includes response.body, "Sat 2 Jan, 11:00 am with Daniel, for Chloe"
      assert_includes response.body, "Back on."
      assert_not_includes response.body, "Sat 19 Dec, 11:00 am"
      assert_includes response.body, %(name="starts_on" value="2026-12-19")
      assert_includes response.body, %(name="ends_on" value="2026-12-26")
      assert_equal "cancelled", jan_2.reload.status

      post "#{PATH}/#{holiday.id}/change", params: { starts_on: "2026-12-19", ends_on: "2026-12-26" }
      assert_redirected_to PATH
      follow_redirect!
      assert_includes response.body, "The holiday is now Sat 19 – Sat 26 Dec. 2 weekly lessons are back on. Daniel has been told."
      assert_equal [ Date.new(2026, 12, 19), Date.new(2026, 12, 26) ], [ holiday.reload.starts_on, holiday.ends_on ]
      assert_equal %w[cancelled confirmed], [ dec_19.reload.status, jan_2.reload.status ]
    end
  end

  test "longer dates say what they cancel, and when the weekly lesson starts again" do
    at_sample_time do
      sign_in_as_lisa
      post PATH, params: { starts_on: "2026-12-19", ends_on: "2026-12-20" }
      holiday = StudentHoliday.sole
      get "#{PATH}/#{holiday.id}/change", params: { starts_on: "2026-12-19", ends_on: "2027-01-03" }
      assert_includes response.body, "From Sat 19 – Sun 20 Dec to Sat 19 Dec – Sun 3 Jan."
      assert_includes response.body, "Sat 2 Jan, 11:00 am with Daniel, for Chloe"
      assert_includes response.body, "Cancelled. Nothing is charged."
      assert_includes response.body, "Chloe&#39;s weekly lesson with Daniel starts again on Sat 9 Jan."
      post "#{PATH}/#{holiday.id}/change", params: { starts_on: "2026-12-19", ends_on: "2027-01-03" }
      follow_redirect!
      assert_includes response.body, "The holiday is now Sat 19 Dec – Sun 3 Jan. Daniel has been told."
      assert_equal "cancelled", jan_2.reload.status
    end
  end

  test "dates that can't be a holiday go back to the list with the reason" do
    with_holiday do |holiday|
      get "#{PATH}/#{holiday.id}/change", params: { starts_on: "2026-12-20", ends_on: "2026-12-18" }
      assert_redirected_to "#{PATH}#row-#{holiday.id}"
      follow_redirect!
      assert_includes response.body, "Pick a first and last day that are today or later, with the last day not before the first."
      # The holiday's row opens with the dates typed, and the reason under them.
      assert_select "#row-#{holiday.id} details.web-kid[open] #holiday-#{holiday.id}-ends[value='2026-12-18'][aria-describedby=holiday-#{holiday.id}-error]"
      assert_select "#holiday-#{holiday.id}-starts[value='2026-12-20']"
      assert_select "#holiday-#{holiday.id}-error", /Pick a first and last day/
      post "#{PATH}/#{holiday.id}/change", params: { starts_on: "soon", ends_on: "9" * 200 }
      assert_redirected_to "#{PATH}#row-#{holiday.id}"
      assert_equal [ Date.new(2026, 12, 19), Date.new(2027, 1, 9) ], [ holiday.reload.starts_on, holiday.ends_on ]
    end
  end

  test "someone else's holiday is not found, and signed out nothing can be changed" do
    holiday = StudentHoliday.create!(learner: chloe, set_by: lisa, starts_on: Date.new(2026, 12, 19), ends_on: Date.new(2027, 1, 9))
    post "#{PATH}/#{holiday.id}/remove"
    assert_redirected_to PATH
    get "#{PATH}/#{holiday.id}/remove"
    assert_redirected_to PATH

    alex = users(:alex)
    alex.update!(password: "correct-horse")
    at_sample_time do
      post "/auth/password", params: { email: alex.email, password: "correct-horse", return_to: PATH }
      get "#{PATH}/#{holiday.id}/remove"
      assert_response :not_found
      # Removing it leads to the list, in the same words for one that never was.
      [ holiday.id, "no-such-holiday" ].each do |id|
        post "#{PATH}/#{id}/remove"
        assert_redirected_to PATH
        follow_redirect!
        assert_select ".web-notice", "That holiday isn't on your list any more."
      end
      post "#{PATH}/#{holiday.id}/change", params: { starts_on: "2026-12-19", ends_on: "2026-12-20" }
      assert_response :not_found
      get "#{PATH}/no-such-holiday/remove"
      assert_response :not_found
      assert_select "h1", "This holiday isn't on your list any more"
      assert_select "a.web-button[href='#{PATH}']", text: "Your holidays"
    end
    assert_equal [ Date.new(2026, 12, 19), Date.new(2027, 1, 9) ], [ holiday.reload.starts_on, holiday.ends_on ]
  end

  test "removed on another device at the same moment: back to the list, which says so" do
    with_holiday do |holiday|
      changes = StudentHolidays::Change.method(:new)
      removed_first = lambda do |found, **options|
        changes.call(StudentHoliday.find(found.id), by: lisa, now: options[:now], dates: nil).call if StudentHoliday.exists?(found.id)
        changes.call(found, **options)
      end
      StudentHolidays::Change.stub(:new, removed_first) { post "#{PATH}/#{holiday.id}/change", params: { starts_on: "2026-12-19", ends_on: "2026-12-20" } }
      assert_redirected_to PATH
      assert_equal "That holiday isn't on your list any more.", flash[:notice]
    end
  end

  test "new dates that are refused at the last press, as another holiday was set meanwhile, are still in the row" do
    with_holiday do |holiday|
      get "#{PATH}/#{holiday.id}/change", params: { starts_on: "2026-12-20", ends_on: "2027-01-15" }
      sent = css_select("form.web-sheet input[type=hidden]").reject { _1["name"] == "authenticity_token" }.map { [ _1["name"], _1["value"] ] }
      StudentHoliday.create!(learner: chloe, set_by: lisa, starts_on: Date.new(2027, 1, 14), ends_on: Date.new(2027, 1, 14))
      post "#{PATH}/#{holiday.id}/change", params: URI.encode_www_form(sent)
      follow_redirect!
      assert_select "#holiday-#{holiday.id}-error", "Chloe already has a holiday in those dates."
      assert_equal %w[2026-12-20 2027-01-15], %w[starts ends].map { css_select("#holiday-#{holiday.id}-#{_1}").sole["value"] }
    end
  end

  # A Wednesday class of Daniel's that Chloe is in every week from 16 Dec.
  def weekly_class(starts_at: "2026-12-16T08:00:00+08:00", repeats: true)
    CoachSport.find_or_create_by!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis)) { _1.hourly_rate_cents = 8000 }
    params = { starts_at: starts_at, duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 4, min_students: 1,
               title: "Beginners' clinic", repeats: repeats, rates: (1..4).map { { students: _1, hourly_rate_cents: 5000 } } }
    GroupClasses::Create.new(coach_profiles(:daniel), ActionController::Parameters.new(params), now: Time.current).call
                        .tap { GroupClasses::Join.new(_1, lisa, now: Time.current, child_names: [ "Chloe" ]).call }
  end

  test "class places that come back are counted beside the lessons, and a class to join again is linked" do
    at_sample_time do
      weekly_class
      one_off = weekly_class(starts_at: "2026-12-22T15:00:00+08:00", repeats: false)
      sign_in_as_lisa
      post PATH, params: { starts_on: "2026-12-19", ends_on: "2026-12-24" }
      holiday = StudentHoliday.sole
      get "#{PATH}/#{holiday.id}/remove"
      assert_select "p", /Chloe's place in Beginners' clinic on Tue 22 Dec, 3:00 pm stays given up\. You can join the class again/
      assert_select "p a[href='/g/#{one_off.shared_code}']", "Open the class"
      # Removing looks as final as it is; changing the dates doesn't.
      assert_select "form.web-sheet button.web-button-danger", "Remove holiday"

      post "#{PATH}/#{holiday.id}/remove"
      follow_redirect!
      assert_select ".web-notice", "The holiday is removed. 1 weekly lesson and 1 class place are back on. Daniel has been told."
    end
  end

  test "with only a class to join again, the page doesn't say that nothing changes" do
    at_sample_time do
      weekly_class(starts_at: "2026-12-22T15:00:00+08:00", repeats: false)
      sign_in_as_lisa
      post PATH, params: { starts_on: "2026-12-22", ends_on: "2026-12-22" }
      get "#{PATH}/#{StudentHoliday.sole.id}/remove"
    end
    assert_select "p", /stays given up/
    assert_select "p", { text: "Nothing changes for your lessons.", count: 0 }
  end

  test "a holiday that has started keeps its first day, and removing it says that the past days stay" do
    with_holiday do |holiday|
      get PATH
      assert_select "#holiday-#{holiday.id}-starts:not([readonly])"
      get "#{PATH}/#{holiday.id}/remove"
      assert_not_includes response.body, "It has started"
      travel_to t("2026-12-21 09:00")
      sign_in_as_lisa
      get PATH
      assert_select "#holiday-#{holiday.id}-starts[readonly][value='2026-12-19']"
      get "#{PATH}/#{holiday.id}/remove"
      assert_select ".web-head-line", /It has started, so the days up to yesterday stay as holiday\./
    end
  end

  test "a holiday that ended while its page was open: the list says so, though it isn't on it any more" do
    with_holiday do |holiday|
      travel_to t("2027-01-10 09:00")
      sign_in_as_lisa
      get "#{PATH}/#{holiday.id}/remove"
      follow_redirect!
      assert_select "#row-#{holiday.id}", 0
      assert_select ".web-error", Copy.refusal("holiday_over")
    end
  end

  test "a class place given up too late for free still costs, and the page says how much before she removes the holiday" do
    at_sample_time do
      with_payments do
        give_card(lisa)
        weekly_class(starts_at: "2026-12-12T15:00:00+08:00", repeats: false)
        sign_in_as_lisa
        post PATH, params: { starts_on: "2026-12-12", ends_on: "2026-12-12" }
        get "#{PATH}/#{StudentHoliday.sole.id}/remove"
        assert_select "p", /stays given up\. You still pay S\$50 for it\. You can join the class again/
      end
    end
  end
end
