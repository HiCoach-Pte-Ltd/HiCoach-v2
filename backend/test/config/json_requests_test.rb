require "test_helper"

# A few people sending requests made to be expensive must not stop the server for everybody (JsonRequests, config/puma.rb).
class JsonRequestsTest < ActionDispatch::IntegrationTest
  test "a request of very many tiny lists or values is refused before anything is made of it" do
    [ "[]", "{}", "1", '"ab"' ].each do |tiny|
      body = %({"email":"x@example.sg","more":[#{([ tiny ] * 50_002).join(",")}]})
      request = ActionDispatch::Request.new(Rack::MockRequest.env_for("/api/v1/sessions", method: "POST", input: body,
                                                                      "CONTENT_TYPE" => "application/json"))
      # Answered with a 400, like any request that isn't JSON.
      error = assert_raises(ActionDispatch::Http::Parameters::ParseError, tiny) { request.request_parameters }
      assert_equal "the request holds too many values", error.cause.message
    end
  end

  test "the fullest calendar an iPhone may send is read" do
    event = { key: "lesson-1", title: "Tennis lesson, Chloe", location: "Kallang Tennis Centre, court 3", notes: "Chloe, Ethan and Mia",
              starts_at: "2026-12-19T11:00:00+08:00", ends_at: "2026-12-19T12:00:00+08:00" }
    body = { phone_id: "a-made-up-phone", events: [ event ] * PhoneCalendars::MOST_EVENTS }.to_json
    assert_operator body.bytesize, :<, 2.megabytes
    post "/api/v1/calendar/phone/sync", params: body, headers: { "Content-Type" => "application/json" }
    assert_response :unauthorized # read, and then asked who it is
  end
end
