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

  test "the price of a lesson booked already is at that lesson's fee, with no advice to charge more" do
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
    advice(rate_cents: 6000, lesson: lesson.id)
    assert_response :ok
    assert_equal({ "receive_line" => "For a 1-hour lesson you receive S$56.84 after HiCoach's S$3.16 fee (3.6% + S$1).",
                   "advice_line" => nil, "suggested_cents" => nil, "use_label" => nil }, body)

    # A price above the lesson's own can't be saved, so nothing is said of it.
    advice(rate_cents: 8001, lesson: lesson.id)
    assert_equal "invalid_rate", body.dig("error", "code")

    # The fee went up after it was booked: the lesson keeps its own.
    Fee.create!(percent_hundredths: 500, flat_cents: 200, package_flat_cents: 100, package_hour_cents: 75, starts_at: t("2026-12-14 00:00"))
    travel_to t("2026-12-14 09:00")
    advice(rate_cents: 6000, lesson: lesson.id)
    assert_match "S$56.84", body["receive_line"]
    advice(rate_cents: 6000)
    assert_no_match "S$56.84", body["receive_line"]

    advice(:other_coach, rate_cents: 6000, lesson: lesson.id)
    assert_response :not_found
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
