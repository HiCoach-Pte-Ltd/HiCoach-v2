require "test_helper"
require "minitest/mock"

# A coach login can send 30 chat messages a minute, and start 30 uploads (spec, "Limits on
# passwords, messages and uploads"), as a
# student login can.
class Api::V1::Coach::SendLimitsTest < ActionDispatch::IntegrationTest
  # The minute counted stands still, however slowly the test runs.
  setup { travel_to t("2026-12-12 08:45") }

  # Request limits count in the cache, and tests run with none: this gives the block a real one.
  def with_counting(&)
    store = ActiveSupport::Cache::MemoryStore.new
    ActionController::Base.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }, &)
  end

  def auth(user) = bearer(sign_in(user))

  def assert_slowed(allowed, headers, &send)
    30.times { send.call(headers) }
    assert_response allowed
    send.call(headers)
    assert_response :too_many_requests
    assert_equal "slow_down", response.parsed_body.dig("error", "code")
  end

  test "the 31st message in a minute waits, and reading the chat doesn't" do
    chat = Conversation.create!(coach_profile: coach_profiles(:daniel), person: users(:lisa))
    headers = auth(:daniel)
    with_counting do
      assert_slowed(:created, headers) do |to|
        post "/api/v1/coach/conversations/#{chat.id}/messages", params: { text: "Hi Lisa." }, headers: to, as: :json
      end
      assert_equal 30, chat.messages.count
      get "/api/v1/coach/conversations/#{chat.id}", headers: headers
      assert_response :ok
    end
  end

  test "the 31st report of a chat in a minute waits" do
    chat = Conversation.create!(coach_profile: coach_profiles(:daniel), person: users(:lisa))
    sent = 0
    with_counting do
      assert_slowed(:created, auth(:daniel)) do |to|
        # Each in its own words: the same words again are the same report.
        post "/api/v1/coach/conversations/#{chat.id}/report", params: { reason: "Rude, #{sent += 1}." }, headers: to, as: :json
      end
      assert_equal 30, chat.reports.count
    end
  end

  test "the 31st upload started in a minute waits" do
    with_counting do
      assert_slowed(:unprocessable_entity, auth(:daniel)) do |to|
        post "/api/v1/coach/media/uploads", params: { kind: "photo", content_type: "text/html", byte_size: 10 }, headers: to, as: :json
      end
    end
  end
end
