require "test_helper"

# What people type about themselves and their children is left out of the server's logs, which write
# down what each request sent.
class LogPrivacyTest < ActionDispatch::IntegrationTest
  PRIVATE = { "name" => "Chloe Moh", "learner_name" => "Chloe", "child_name" => "Chloe", "child_names" => [ "Chloe", "Ethan" ],
              "birth_year" => "2017", "child_birth_year" => "2017", "child_birth_years" => [ "2017" ],
              "whatsapp_number" => "+65 8000 0000", "mobile" => "+65 8000 0000", "location_name" => "1 Example Road",
              "location_detail" => "Unit 01-01", "trips_start_from" => "1 Example Road", "text" => "See you at the court.",
              "title" => "Chloe's backhand",
              "note" => "Sore elbow", "reason" => "Not well", "detail" => "Not well", "words" => "A kind coach.", "query" => "Chloe",
              "decision" => "Chloe was there.", "let_in" => "may@example.com" }.freeze
  # What says which request went wrong stays readable.
  KEPT = { "id" => "7", "lesson_id" => "7", "scope" => "this_lesson", "starts_at" => "2026-12-19T11:00:00+08:00", "platform" => "ios",
           "allows_notifications" => true, "place_id" => "7", "rate_cents" => 8000 }.freeze

  test "the logs hide names, numbers, places, notes and messages, wherever they are in a request" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal PRIVATE.transform_values { "[FILTERED]" }, filter.filter(PRIVATE)
    assert_equal({ "student" => { "name" => "[FILTERED]" } }, filter.filter("student" => { "name" => "Chloe" }))
    assert_equal KEPT, filter.filter(KEPT)
  end

  test "the logs hide what opens a calendar file, a private file or Google Calendar's way back" do
    log = logged do
      get "/calendar/lesson?t=opens-a-lesson"
      get "/calendar/google/return?state=sealed-note"
    end
    assert_includes log, "/calendar/lesson?t=[FILTERED]"
    assert_no_match(/opens-a-lesson|sealed-note/, log)
    # Rails writes the address a page sends the browser on to through the same list.
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal({ "X-Goog-Signature" => "[FILTERED]", "X-Goog-Expires" => "300" },
                 filter.filter("X-Goog-Signature" => "ab12", "X-Goog-Expires" => "300"))
  end

  test "the logs hide the code of a link that says who a child is, makes someone a parent or stops their reminders" do
    invite = ParentInvite.create!(learner: learners(:chloe), invited_by: users(:lisa), expires_at: 7.days.from_now)
    stop = Emails.stop_url(users(:lisa)).split("/").last
    link = "K7QM4-XP2RD"
    log = logged do
      get "/parent/#{invite.display_code}"
      post "/parent/#{invite.display_code}/join" # signed out: sent back to the link's page
      post "/auth/password", params: { email: "x@example.sg", password: "wrong", return_to: "/parent/#{invite.display_code}" }
      get "/home?return_to=%2Fparent%2F#{invite.display_code}"
      get "/emails/stop/#{stop}"
      post "/emails/stop/#{stop}"
      get "/l/#{link}"
      get "/l/#{link}/decline"
      get "/api/v1/student/lesson_links/#{link}"
    end
    [ invite.display_code, invite.code, stop, link ].each { assert_not_includes log, _1 }
    # Which page it was stays.
    [ %(GET "/parent/[FILTERED]"), %(POST "/parent/[FILTERED]/join"), %(GET "/l/[FILTERED]/decline"),
      %(GET "/api/v1/student/lesson_links/[FILTERED]"), %(GET "/emails/stop/[FILTERED]") ].each { assert_includes log, _1 }
  end

  test "a package's and a class's address, and any other page's, are logged as they are" do
    log = logged { [ "/p/K7QM4-XP2RD", "/g/K7QM4-XP2RD", "/home/lessons/7", "/daniel-reyes/book" ].each { get _1 } }
    [ "/p/K7QM4-XP2RD", "/g/K7QM4-XP2RD", "/home/lessons/7", "/daniel-reyes/book" ].each { assert_includes log, %(GET "#{_1}") }
  end

  test "a message from Airwallex is logged without what it is about" do
    log = logged do
      post "/webhooks/airwallex", params: { id: "evt_1", data: { object: { phone_number: "+6590000001", card: { last4: "4242" } } } }, as: :json
    end
    assert_includes log, '"id" => "evt_1", "data" => "[FILTERED]"'
    assert_no_match(/6590000001|4242/, log)
  end

  test "a request that isn't JSON is refused in words that don't quote it" do
    request = ActionDispatch::Request.new(Rack::MockRequest.env_for("/", method: "POST", input: '{"password":my-own-password}', "CONTENT_TYPE" => "application/json"))
    error = assert_raises(ActionDispatch::Http::Parameters::ParseError) { request.request_parameters }
    assert_equal "the request isn't JSON", error.cause.message
    assert_not_includes error.full_message, "my-own-password"
  end

  test "a database error says what is wrong and not whose row it was" do
    insert = "INSERT INTO users (email, name, created_at, updated_at) VALUES"
    [ [ ActiveRecord::NotNullViolation, "('zephyrine@example.sg', NULL, now(), now())", 'null value in column "name" of relation "users"' ],
      [ ActiveRecord::RecordNotUnique, "('#{users(:lisa).email}', 'Zephyrine', now(), now())", "index_users_on_open_email" ] ].each do |kind, values, says|
      error = assert_raises(kind) { User.transaction(requires_new: true) { User.connection.execute("#{insert} #{values}") } }
      assert_includes error.message, says
      assert_no_match(/#{users(:lisa).email}|zephyrine/i, error.message)
    end
  end

  test "a request writes no name or birth year to the log" do
    log = logged do
      post "/api/v1/student/children", params: { name: "Zephyrine", birth_year: 2017 }, headers: bearer(sign_in(:lisa)), as: :json
      assert_response :created
    end
    sent = log.lines.grep(/Parameters:/).last
    assert_includes sent, '"name" => "[FILTERED]", "birth_year" => "[FILTERED]"'
    assert_not_includes log, "Zephyrine"
  end

  test "an email's job is logged without what the email is given" do
    log = logged { CodeMailer.parent_took_over("may@example.com", "May Lim").deliver_later }
    assert_includes log, "Enqueued SendEmailJob"
    assert_no_match(/may@example\.com|May Lim/, log)
  end

  private

  # What the server writes to its log meanwhile.
  def logged
    log = StringIO.new
    logger = ActiveSupport::Logger.new(log)
    Rails.logger.broadcast_to(logger)
    yield
    log.string
  ensure
    Rails.logger.stop_broadcasting_to(logger)
  end
end
