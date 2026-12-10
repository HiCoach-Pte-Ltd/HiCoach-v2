require "test_helper"

class RefreshRainJobTest < ActiveJob::TestCase
  test "does nothing while the rain sources are off" do
    assert_nothing_raised { RefreshRainJob.perform_now }
    assert_equal 0, WeatherFeed.count
  end

  test "runs every 5 minutes in development and production" do
    config = YAML.load_file(Rails.root.join("config/recurring.yml"))
    %w[development production].each do |env|
      entry = config.fetch(env).fetch("refresh_rain")
      assert_equal "RefreshRainJob", entry["class"]
      assert_equal "3-59/5 * * * *", entry["schedule"], "minutes 3, 8, 13 and so on"
    end
  end
end
