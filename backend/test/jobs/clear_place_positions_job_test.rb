require "test_helper"

class ClearPlacePositionsJobTest < ActiveJob::TestCase
  test "clears the positions held for 30 days at the time it runs" do
    old = Place.create!(google_place_id: "ChIJold", latitude: 1.3, longitude: 103.8, position_fetched_at: t("2026-11-01 09:00"))
    fresh = Place.create!(google_place_id: "ChIJfresh", latitude: 1.3, longitude: 103.8, position_fetched_at: t("2026-12-10 09:00"))

    travel_to(t("2026-12-12 03:47")) { ClearPlacePositionsJob.perform_now }
    assert_nil old.reload.latitude
    assert_equal BigDecimal("1.3"), fresh.reload.latitude
  end

  test "runs every day in development and production" do
    config = YAML.load_file(Rails.root.join("config/recurring.yml"))
    %w[development production].each do |env|
      entry = config.fetch(env).fetch("clear_place_positions")
      assert_equal "ClearPlacePositionsJob", entry["class"]
      assert_equal "47 3 * * * Asia/Singapore", entry["schedule"]
    end
  end
end
