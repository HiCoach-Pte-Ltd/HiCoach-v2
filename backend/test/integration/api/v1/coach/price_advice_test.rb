require "test_helper"

# The fee and the price advice under an hourly rate as a coach types it (Coach::PriceAdvice).
class CoachPriceAdviceApiTest < ActionDispatch::IntegrationTest
  def body = response.parsed_body

  def advice(fixture = :daniel, **params)
    get "/api/v1/coach/price_advice", params: params, headers: auth(fixture)
  end

  test "a rate answers with what the coach receives and the rate to charge" do
    advice(rate_cents: 8000)
    assert_response :ok
    assert_matches_example "coach_price_advice.json", body
    assert_equal JSON.parse(Rails.root.join("../docs/api/examples/coach_price_advice.json").read), body
  end

  test "a group class rate is worded for each student" do
    advice(rate_cents: 5000, per: "student")
    assert_response :ok
    assert_equal [ "From each student in a 1-hour class you receive S$47.20 after HiCoach's S$2.80 fee (3.6% + S$1).",
                   "To receive S$50 from each student, charge S$53.", 5300, "Use S$53" ],
                 body.values_at("receive_line", "advice_line", "suggested_cents", "use_label")
  end

  test "a monthly price says what comes in from a month with five classes and with four" do
    advice(rate_cents: 18_000, per: "month", duration_minutes: 60)
    assert_response :ok
    assert_equal [ "From each student you receive S$170.52 in a month with 5 classes and S$171.02 in one with 4, after " \
                   "HiCoach's fee (3.6% + S$0.50 + S$0.50 an hour).",
                   "To receive S$180 from each student, charge S$190.", 19_000, "Use S$190" ],
                 body.values_at("receive_line", "advice_line", "suggested_cents", "use_label")

    advice(rate_cents: 100, per: "month", duration_minutes: 60)
    assert_response :unprocessable_entity
    assert_equal "class_monthly_price", body.dig("error", "code")
  end

  test "a rate outside S$1.04 to S$1,000, or none, is refused" do
    [ { rate_cents: 103 }, { rate_cents: 100_001 }, { rate_cents: "lots" }, {} ].each do |params|
      advice(**params)
      assert_equal [ 422, "invalid_rate" ], [ response.status, body.dig("error", "code") ], params.inspect
    end
  end

  test "it is for coaches: signed out is refused, and so is a student" do
    get "/api/v1/coach/price_advice", params: { rate_cents: 8000 }
    assert_response :unauthorized
    advice(:lisa, rate_cents: 8000)
    assert_response :forbidden
  end
end
