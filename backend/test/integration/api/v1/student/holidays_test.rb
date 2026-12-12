require "test_helper"

# "Holidays" in the app (piece A9, 3, server part): hicoach.app/account/holidays as JSON, through the same
# services (StudentHolidays::Plan, Set and Change) and sentences. Sat 12 Dec 2026, 8:45 am: Lisa Moh pays with
# credit for her daughter Chloe's Saturday 11:00 am lessons with Daniel: today, Sat 19 Dec and Sat 2 Jan are
# made, Sat 26 Dec is skipped for Daniel's own holiday, and Sat 9 Jan isn't made yet. Tom Lee is Chloe's
# father; Marcus Tan is from another family.
class StudentHolidaysApiTest < ActionDispatch::IntegrationTest
  HOLIDAYS = "/api/v1/student/holidays".freeze
  AWAY = { starts_on: "2026-12-19", ends_on: "2027-01-09" }.freeze

  def lisa = users(:lisa)
  def chloe = learners(:chloe)
  def body = response.parsed_body
  def error = body["error"].values_at("code", "message")
  def statuses = %i[chloe_today chloe_dec_19 chloe_jan_2].map { lessons(_1).reload.status }

  # Everything a holiday can change about lessons and money: cancellations, skipped weeks, credit reserved
  # or used, card payments, and who was told.
  def booked
    [ Cancellation.order(:id).pluck(:lesson_id, :inside_window, :waived_minutes), SeriesWeek.order(:id).pluck(:id, :status, :reason), statuses,
      CreditUse.order(:id).pluck(:lesson_id, :minutes, :status), CardPayment.order(:id).pluck(:id, :status, :charged_cents),
      Notification.count, StudentHoliday.order(:id).pluck(:id, :starts_on, :ends_on) ]
  end

  setup { travel_to t("2026-12-12 08:45") }

  # A GET sends its params in the address, as the app does; the others send JSON.
  def ask(verb, path, params, headers = {})
    send(verb, path, params: params, headers: headers, as: (:json unless verb == :get))
  end

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  def tom
    @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse", whatsapp_number: "+6591239876")
  end

  def tom_headers
    post "/api/v1/sessions", params: { email: tom.email, password: "correct-horse" }, as: :json
    bearer(response.parsed_body.fetch("token"))
  end

  # Lisa sets Chloe's holiday, Sat 19 Dec to Sat 9 Jan, as hicoach.app would.
  def lisa_sets_it
    StudentHolidays::Set.new(lisa, learners: [ chloe ], starts_on: Date.new(2026, 12, 19), ends_on: Date.new(2027, 1, 9), now: Time.current).call.sole
  end

  test "with no holiday, Lisa's screen has hicoach.app's words, the form and the earliest day" do
    get HOLIDAYS, headers: auth(:lisa)
    assert_response :ok
    assert_equal [ "Holidays", "Tell your coaches when you're away. Lessons in those dates are cancelled, no weekly lessons are made in them, " \
                               "and your weekly lessons carry on afterwards.", [] ], body.values_at("title", "intro", "holidays")
    assert_equal [ "No holidays set.", "Away soon? Add the first and last day below, and you see what it changes before anything is set.", nil ],
                 body.values_at("none_line", "none_hint", "nobody_line")
    # Lisa has no lessons of her own, so Chloe is away without being picked.
    assert_equal({ "title" => "Add a holiday", "who_label" => "Who is away?", "ask_who" => false,
                   "people" => [ { "id" => chloe.id, "name" => "Chloe", "ticked" => true } ], "button" => "See what it changes" }, body["add"])
    assert_equal [ "2026-12-12", "https://hicoach.app/account/holidays" ], body.values_at("earliest_day", "web_url")
    assert_equal({ "first_day" => "First day away", "last_day" => "Last day away", "change" => "Change dates", "remove" => "Remove holiday" },
                 body["words"])
  end

  test "the example: the preview says what Chloe's holiday changes, and changes nothing" do
    assert_no_changes -> { booked } do
      get "#{HOLIDAYS}/preview", params: AWAY, headers: auth(:lisa)
    end
    assert_response :ok
    assert_matches_example "student_holiday_preview.json", body
    assert_equal [ "Holiday, Sat 19 Dec – Sat 9 Jan", "Away: Chloe.", nil, nil ], body.values_at("title", "away_line", "warning", "nothing_line")
    assert_equal [ [ "Sat 19 Dec, 11:00 am with Daniel, for Chloe", "Cancelled. Nothing is charged.", false ],
                   [ "Sat 2 Jan, 11:00 am with Daniel, for Chloe", "Cancelled. Nothing is charged.", false ],
                   [ "Sat 9 Jan, 11:00 am with Daniel, for Chloe", "No lesson that week.", false ] ],
                 body["lines"].map { _1.values_at("title", "detail", "charged") }
    assert_equal [ [ "Chloe's weekly lesson with Daniel starts again on Sat 16 Jan." ], "Daniel is told.", "Set holiday", "Go back" ],
                 body.values_at("resume_lines", "told_line", "button", "back_label")
    assert_equal [ "2026-12-19", "2027-01-09", [ chloe.id ] ], body.values_at("starts_on", "ends_on", "learner_ids")
  end

  test "Lisa sets it: the lessons are cancelled, and the answer has the notice and the screen; sent again, nothing happens twice" do
    post HOLIDAYS, params: AWAY, headers: auth(:lisa), as: :json
    assert_response :created
    assert_equal "Your holiday, Sat 19 Dec – Sat 9 Jan, is set. Daniel has been told.", body["notice"]
    assert_matches_example "student_holidays.json", body["screen"]
    holiday = StudentHoliday.sole
    assert_equal [ { "id" => holiday.id, "dates" => "Sat 19 Dec – Sat 9 Jan", "who" => "Chloe", "set_by_line" => nil, "starts_on" => "2026-12-19",
                     "ends_on" => "2027-01-09", "first_day_stays" => false, "may_change" => true } ], body.dig("screen", "holidays")
    assert_equal [ nil, nil ], body["screen"].values_at("none_line", "none_hint")
    assert_equal %w[confirmed cancelled cancelled], statuses
    assert_equal 1, Notification.where(kind: "student_holiday_set", user: users(:daniel)).count

    assert_no_changes -> { booked } do
      post HOLIDAYS, params: AWAY, headers: auth(:lisa), as: :json
    end
    assert_response :conflict
    assert_equal [ "holiday_overlaps", "Chloe already has a holiday in those dates." ], error
  end

  test "a holiday from today: the preview says the late lesson's credit is used; set twice, it is used once" do
    dates = { starts_on: "2026-12-12", ends_on: "2026-12-13" }
    get "#{HOLIDAYS}/preview", params: dates, headers: auth(:lisa)
    assert_equal [ [ "Sat 12 Dec, 11:00 am with Daniel, for Chloe",
                     "Cancelled. It's less than 24 hours before the lesson, so your 1 h of credit for the lesson is used and doesn't come back.", true ] ],
                 body["lines"].map { _1.values_at("title", "detail", "charged") }

    post HOLIDAYS, params: dates, headers: auth(:lisa), as: :json
    assert_response :created
    assert_equal "cancelled", lessons(:chloe_today).reload.status
    assert lessons(:chloe_today).cancellation.charged?
    assert_no_changes -> { booked } do
      post HOLIDAYS, params: dates, headers: auth(:lisa), as: :json
    end
    assert_response :conflict
  end

  test "changing the dates: the preview says what comes back, and the change is made once when sent twice" do
    holiday = lisa_sets_it
    shorter = { starts_on: "2026-12-19", ends_on: "2026-12-26" }
    assert_no_changes -> { booked } do
      get "#{HOLIDAYS}/#{holiday.id}/change_preview", params: shorter, headers: auth(:lisa)
    end
    assert_response :ok
    assert_matches_example "student_holiday_change_preview.json", body
    assert_equal [ holiday.id, "Change Chloe's holiday?", [ "From Sat 19 Dec – Sat 9 Jan to Sat 19 – Sat 26 Dec." ] ],
                 body.values_at("id", "title", "intro_lines")
    assert_equal [ [ "Sat 2 Jan, 11:00 am with Daniel, for Chloe", "Back on." ], [ "Sat 9 Jan, 11:00 am with Daniel, for Chloe", "Back on." ] ],
                 body["lines"].map { _1.values_at("title", "detail") }
    assert_equal [ "Daniel is told.", "Change dates", false, "Keep the holiday as it is", "2026-12-19", "2026-12-26" ],
                 body.values_at("told_line", "button", "removing", "keep_label", "starts_on", "ends_on")

    patch "#{HOLIDAYS}/#{holiday.id}", params: shorter, headers: auth(:lisa), as: :json
    assert_response :ok
    assert_equal "The holiday is now Sat 19 – Sat 26 Dec. 2 weekly lessons are back on. Daniel has been told.", body["notice"]
    assert_equal [ "Sat 19 – Sat 26 Dec" ], body.dig("screen", "holidays").pluck("dates")
    assert_equal %w[confirmed cancelled confirmed], statuses

    assert_no_changes -> { booked } do
      patch "#{HOLIDAYS}/#{holiday.id}", params: shorter, headers: auth(:lisa), as: :json
    end
    assert_response :ok
    assert_equal "The holiday is now Sat 19 – Sat 26 Dec.", body["notice"]
  end

  test "removing: the preview asks first, the lessons come back once, and sent again it is not found" do
    holiday = lisa_sets_it
    get "#{HOLIDAYS}/#{holiday.id}/change_preview", headers: auth(:lisa)
    assert_response :ok
    assert_equal [ "Remove Chloe's holiday?", [ "Sat 19 Dec – Sat 9 Jan." ], "Remove holiday", true, nil, nil ],
                 body.values_at("title", "intro_lines", "button", "removing", "starts_on", "ends_on")
    assert_equal [ "Back on." ] * 3, body["lines"].pluck("detail")
    assert_equal %w[confirmed cancelled cancelled], statuses

    delete "#{HOLIDAYS}/#{holiday.id}", headers: auth(:lisa)
    assert_response :ok
    assert_equal "The holiday is removed. 3 weekly lessons are back on. Daniel has been told.", body["notice"]
    assert_equal [ [], "No holidays set." ], body["screen"].values_at("holidays", "none_line")
    assert_equal %w[confirmed confirmed confirmed], statuses

    assert_no_changes -> { booked } do
      delete "#{HOLIDAYS}/#{holiday.id}", headers: auth(:lisa)
    end
    assert_response :not_found
    assert_equal [ "not_found", "That holiday isn't in your schedule." ], error
  end

  test "a holiday that has started ends yesterday when removed; removed again, it is over" do
    holiday = StudentHoliday.create!(learner: chloe, starts_on: Date.new(2026, 12, 10), ends_on: Date.new(2026, 12, 20), set_by: lisa)
    get HOLIDAYS, headers: auth(:lisa)
    assert_equal [ true ], body["holidays"].pluck("first_day_stays")
    delete "#{HOLIDAYS}/#{holiday.id}", headers: auth(:lisa)
    assert_response :ok
    assert_equal "The holiday has ended.", body["notice"]
    assert_equal Date.new(2026, 12, 11), holiday.reload.ends_on

    assert_no_changes -> { booked } do
      delete "#{HOLIDAYS}/#{holiday.id}", headers: auth(:lisa)
    end
    assert_response :conflict
    assert_equal [ "holiday_over", "That holiday is over, so there is nothing to change." ], error
  end

  test "refusals answer with the code and hicoach.app's sentence, and change nothing" do
    headers = auth(:lisa)
    own = Learner.create!(user: lisa, name: lisa.name)
    date = "Pick a first and last day that are today or later, with the last day not before the first."
    [ [ { starts_on: "2026-12-01", ends_on: "2026-12-19" }, 422, "invalid_date", date ],
      [ { starts_on: "2026-12-20", ends_on: "2026-12-19" }, 422, "invalid_date", date ],
      [ { starts_on: "", ends_on: "" }, 422, "invalid_date", date ],
      [ {}, 422, "invalid_date", date ],
      [ { starts_on: "next week", ends_on: [ "2026-12-19" ] }, 422, "invalid_date", date ],
      [ AWAY.merge(learner_ids: []), 409, "holiday_nobody", "Tick who is away." ] ].each do |params, status, *refusal|
      %i[get post].each do |verb|
        assert_no_changes -> { booked } do
          ask(verb, verb == :get ? "#{HOLIDAYS}/preview" : HOLIDAYS, { learner_ids: [ own.id ] }.merge(params), headers)
        end
        assert_response status, "#{verb} #{params}"
        assert_equal refusal, error
      end
    end

    holiday = lisa_sets_it
    get "#{HOLIDAYS}/#{holiday.id}/change_preview", params: { starts_on: "2026-12-19", ends_on: "2026-12-18" }, headers: headers
    assert_equal [ 422, "invalid_date" ], [ response.status, body.dig("error", "code") ]
    patch "#{HOLIDAYS}/#{holiday.id}", params: { starts_on: "2026-12-19" }, headers: headers, as: :json
    assert_equal [ 422, "invalid_date" ], [ response.status, body.dig("error", "code") ]
    assert_equal [ Date.new(2026, 12, 19), Date.new(2027, 1, 9) ], [ holiday.reload.starts_on, holiday.ends_on ]
  end

  test "a holiday of more than a month has no maximum: the preview warns, in case the dates were a slip" do
    get "#{HOLIDAYS}/preview", params: { starts_on: "2026-12-19", ends_on: "2027-03-18" }, headers: auth(:lisa)
    assert_response :ok
    assert_equal "This holiday is 3 months long. Is that right?", body["warning"]
  end

  test "Lisa with lessons of her own picks who is away" do
    own = Learner.create!(user: lisa, name: lisa.name)
    get HOLIDAYS, headers: auth(:lisa)
    assert_equal [ true, [ [ own.id, "Me" ], [ chloe.id, "Chloe" ] ] ], [ body.dig("add", "ask_who"), body.dig("add", "people").map { _1.values_at("id", "name") } ]
    get "#{HOLIDAYS}/preview", params: AWAY.merge(learner_ids: [ own.id, chloe.id ]), headers: auth(:lisa)
    assert_equal "Away: you and Chloe.", body["away_line"]
    post HOLIDAYS, params: AWAY.merge(learner_ids: [ chloe.id ]), headers: auth(:lisa), as: :json
    assert_response :created
    assert_equal [ chloe ], StudentHoliday.all.map(&:learner)
  end

  test "Tom, Chloe's second parent, changes the holiday Lisa set and sets one of his own for Chloe" do
    holiday = lisa_sets_it
    ParentLinks.accept(ParentLinks.create(lisa, chloe, now: Time.current), tom, now: Time.current)
    headers = tom_headers
    get HOLIDAYS, headers: headers
    assert_equal [ [ holiday.id, "Chloe", "Set by Lisa Moh." ] ], body["holidays"].map { _1.values_at("id", "who", "set_by_line") }
    patch "#{HOLIDAYS}/#{holiday.id}", params: { starts_on: "2026-12-19", ends_on: "2026-12-26" }, headers: headers, as: :json
    assert_response :ok
    assert_equal %w[confirmed cancelled confirmed], statuses
    # Lisa pays for the lessons that came back, so she is told.
    assert Notification.exists?(kind: "student_holiday_changed", user: lisa)

    post HOLIDAYS, params: { starts_on: "2027-01-30", ends_on: "2027-01-31" }, headers: headers, as: :json
    assert_response :created
    assert_equal [ tom ], StudentHoliday.where(starts_on: Date.new(2027, 1, 30)).map(&:set_by)
  end

  test "a holiday Daniel set for Chloe: Lisa sees who set it and can remove it, and Daniel is told" do
    holiday = StudentHolidays::Set.new(users(:daniel), learners: [ chloe ], starts_on: Date.new(2026, 12, 19), ends_on: Date.new(2027, 1, 9),
                                       now: Time.current, coach: coach_profiles(:daniel)).call.sole
    get HOLIDAYS, headers: auth(:lisa)
    assert_equal [ [ "Set by Daniel Reyes, for lessons with Daniel only.", true ] ], body["holidays"].map { _1.values_at("set_by_line", "may_change") }
    delete "#{HOLIDAYS}/#{holiday.id}", headers: auth(:lisa)
    assert_response :ok
    assert_not StudentHoliday.exists?(holiday.id)
    assert_equal [ users(:daniel) ], Notification.where(kind: "student_holiday_removed").map(&:user)
  end

  test "another family's child or holiday is not found, signed out is 401, and a coach with no student side has nobody to set one for" do
    holiday = lisa_sets_it
    paths = [ [ :get, "#{HOLIDAYS}/#{holiday.id}/change_preview" ], [ :patch, "#{HOLIDAYS}/#{holiday.id}" ], [ :delete, "#{HOLIDAYS}/#{holiday.id}" ] ]
    [ [ :get, HOLIDAYS ], [ :get, "#{HOLIDAYS}/preview" ], [ :post, HOLIDAYS ], *paths ].each do |verb, path|
      ask(verb, path, AWAY)
      assert_response :unauthorized, path
    end

    %i[marcus daniel].each do |who|
      headers = auth(who)
      get HOLIDAYS, headers: headers
      assert_equal [], body["holidays"], who
      assert_no_changes -> { booked } do
        paths.each do |verb, path|
          ask(verb, path, { starts_on: "2026-12-19", ends_on: "2026-12-20" }, headers)
          assert_response :not_found, "#{who} #{path}"
          assert_equal [ "not_found", "That holiday isn't in your schedule." ], error
        end
        [ [ :get, "#{HOLIDAYS}/preview" ], [ :post, HOLIDAYS ] ].each do |verb, path|
          ask(verb, path, { starts_on: "2027-01-30", ends_on: "2027-01-31", learner_ids: [ chloe.id ] }, headers)
          assert_response :not_found, "#{who} #{path}"
          assert_equal [ "not_found", "That child isn't on your list." ], error
        end
      end
    end

    get HOLIDAYS, headers: auth(:daniel)
    assert_equal [ nil, "A holiday is for lessons you have booked. Book a lesson first.", nil ], body.values_at("none_hint", "nobody_line", "add")
    post HOLIDAYS, params: { starts_on: "2027-01-30", ends_on: "2027-01-31" }, headers: auth(:daniel), as: :json
    assert_equal [ 409, "holiday_nobody" ], [ response.status, body.dig("error", "code") ]
    delete "#{HOLIDAYS}/nonsense", headers: auth(:lisa)
    assert_response :not_found
  end

  test "a switched-off account's token opens nothing" do
    headers = auth(:lisa)
    lisa.update_columns(switched_off_at: Time.current)
    get HOLIDAYS, headers: headers
    assert_response :unauthorized
    assert_equal "account_switched_off", body.dig("error", "code")
    assert_no_difference("StudentHoliday.count") { post HOLIDAYS, params: AWAY, headers: headers, as: :json }
    assert_response :unauthorized
  end
end
