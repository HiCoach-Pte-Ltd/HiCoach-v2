require "test_helper"

# What people type about themselves and their children is left out of the server's logs, which write
# down what each request sent.
class LogPrivacyTest < ActionDispatch::IntegrationTest
  PRIVATE = { "name" => "Chloe Moh", "learner_name" => "Chloe", "child_name" => "Chloe", "child_names" => [ "Chloe", "Ethan" ],
              "birth_year" => "2017", "child_birth_year" => "2017", "child_birth_years" => [ "2017" ],
              "whatsapp_number" => "+65 8000 0000", "mobile" => "+65 8000 0000", "location_name" => "1 Example Road",
              "location_detail" => "Unit 01-01", "trips_start_from" => "1 Example Road", "text" => "See you at the court.",
              "title" => "Chloe's backhand",
              "note" => "Sore elbow", "reason" => "Not well", "detail" => "Not well", "words" => "A kind coach.", "query" => "Chloe" }.freeze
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

  test "a request writes no name or birth year to the log" do
    log = logged { post "/api/v1/student/children", params: { name: "Zephyrine", birth_year: 2017 }, headers: bearer(sign_in(:lisa)), as: :json }
    assert_response :created
    sent = log.lines.grep(/Parameters:/).last
    assert_includes sent, '"name" => "[FILTERED]", "birth_year" => "[FILTERED]"'
    assert_not_includes log, "Zephyrine"
  end

  private

  # What the server writes to its log during the block.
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
