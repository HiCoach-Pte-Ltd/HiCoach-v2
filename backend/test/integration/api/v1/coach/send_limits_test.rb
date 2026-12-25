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

  test "the 31st save of a lesson's details in a minute waits" do
    saved = 0
    with_counting do
      assert_slowed(:ok, auth(:daniel)) do |to|
        patch "/api/v1/coach/lessons/#{lessons(:chloe_dec_19).id}", params: { title: "Serve #{saved += 1}" }, headers: to, as: :json
      end
    end
  end

  # New lesson as the app asks about it, with a place picked or typed.
  def check(headers, **place)
    get "/api/v1/coach/lesson_links/check", headers: headers,
        params: { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false, sport_id: sports(:tennis).id, place_chosen_by: "coach", **place }
  end

  test "lessons with a picked place: 100 requests a minute and 1,500 a day, counted together; a typed place isn't counted" do
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
    headers = auth(:daniel)
    picked = { place_id: Place.create!(google_place_id: "ChIJkallang", latitude: 1.3, longitude: 103.8, position_fetched_at: Time.current).id }
    charge = -> { post "/api/v1/coach/lessons/#{lessons(:chloe_dec_19).id}/place_charge", params: picked, headers: headers, as: :json }
    with_counting do
      99.times { check(headers, **picked) }
      charge.call
      assert_not_equal 429, response.status
      charge.call
      assert_equal [ 429, "slow_down" ], [ response.status, response.parsed_body.dig("error", "code") ]
      check(headers)
      assert_response :ok

      # The rest of the day, a minute at a time.
      14.times do
        travel 1.minute
        100.times { check(headers, **picked) }
      end
      assert_response :ok
      travel 1.minute
      check(headers, **picked)
      assert_equal [ 429, Copy.refusal("slow_down_today") ], [ response.status, response.parsed_body.dig("error", "message") ]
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
