require "test_helper"

class CoachStatsApiTest < ActionDispatch::IntegrationTest
  def stats(query = "")
    travel_to(t("2026-12-12 08:45")) { get "/api/v1/coach/stats#{query}", headers: auth(:daniel) }
    assert_response :ok
    response.parsed_body
  end

  # A lesson weather cancelled, and a package used up and bought again, which Daniel's sample data
  # doesn't have.
  def weather_and_package
    coach = coach_profiles(:daniel)
    wet = create_confirmed(learner: :marcus, starts_at: t("2026-12-02 05:00"), ends_at: t("2026-12-02 06:00"), status: "cancelled")
    Cancellation.create!(lesson: wet, reason: "weather", inside_window: false, cancelled_at: t("2026-12-02 05:00"))
    package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 3, price_cents: 24_000)
    travel_to t("2026-12-12 08:45") do
      buy = lambda do |at|
        purchase = PackagePurchase.create!(package: package, coach_profile: coach, sport: sports(:tennis), payer: users(:ravi_nair), hours: 3,
                                           price_cents: 24_000, expiry_weeks: 52, payout: "per_lesson")
        Packages::Buy.grant(purchase, charged_cents: 0, now: t(at))
      end
      buy["2026-12-01 09:00"]
      made = create_confirmed(learner: :ravi_nair, starts_at: t("2026-12-03 04:00"), ends_at: t("2026-12-03 07:00"))
      made.update!(status: "completed")
      buy["2026-12-04 09:00"]
    end
  end

  test "GET /api/v1/coach/stats has the shape of docs/api/examples/coach_stats.json" do
    asked = create_request(learner: :marcus, starts_at: t("2027-01-05 07:00"), ends_at: t("2027-01-05 08:00"), created_at: t("2026-12-11 11:00"))
    LessonEvent.record!(asked, "declined", at: t("2026-12-11 11:42"), user: users(:daniel))
    weather_and_package
    missed = create_confirmed(learner: :marcus, starts_at: t("2026-12-11 05:00"), ends_at: t("2026-12-11 06:00"), status: "completed")
    StudentNoShows.record(missed, now: t("2026-12-11 05:20"))
    body = stats
    assert_matches_example "coach_stats.json", body
    assert_equal({ "label" => "Student didn't show up", "line" => "1" }, body["lessons"]["rows"].last)
    assert_equal [ "2026-12", "Your open hours, December so far", "Rest of December" ],
                 [ body["period"], body["hours"]["title"], body["rest"]["title"] ]
    assert_equal [ 100, 100 ], [ body["hours"], body["rest"] ].map { |hours| hours["parts"].sum { _1["percent"] } }
  end

  test "the period asked for is answered" do
    body = stats("?period=2026-11")
    assert_equal [ "2026-11", nil ], [ body["period"], body["rest"] ]
  end

  test "stats are for coaches only" do
    get "/api/v1/coach/stats"
    assert_response :unauthorized
    get "/api/v1/coach/stats", headers: auth(:lisa)
    assert_response :forbidden
  end
end
