require "test_helper"
require "fugit"
require "minitest/mock"

class ExtendSeriesJobTest < ActiveJob::TestCase
  test "extends every active series and no other" do
    travel_to t("2026-12-15 03:17") do
      ExtendSeriesJob.perform_now
    end
    assert Lesson.exists?(recurring_series: recurring_series(:ravi_mondays), starts_at: t("2027-01-11 19:00"))
    assert Lesson.exists?(recurring_series: recurring_series(:chloe_saturdays), starts_at: t("2027-01-09 11:00"))
    assert Lesson.exists?(recurring_series: recurring_series(:sarah_chen_thursdays), starts_at: t("2027-01-07 18:00"))
    refute Lesson.exists?(recurring_series: recurring_series(:sarah_koh_wednesdays))
  end

  test "a series that fails is reported and the others are still extended" do
    ravi = recurring_series(:ravi_mondays)
    original = Series::Extend.method(:new)
    failing = ->(series, **options) { series == ravi ? raise(ActiveRecord::RecordInvalid) : original.call(series, **options) }
    Series::Extend.stub(:new, failing) do
      assert_error_reported(ActiveRecord::RecordInvalid) do
        travel_to(t("2026-12-15 03:17")) { ExtendSeriesJob.perform_now }
      end
    end
    refute Lesson.exists?(recurring_series: ravi, starts_at: t("2027-01-11 19:00"))
    assert Lesson.exists?(recurring_series: recurring_series(:chloe_saturdays), starts_at: t("2027-01-09 11:00"))
    assert Lesson.exists?(recurring_series: recurring_series(:sarah_chen_thursdays), starts_at: t("2027-01-07 18:00"))
  end

  test "runs daily at 3:17 am Singapore time in development and production" do
    config = YAML.load_file(Rails.root.join("config/recurring.yml"))
    %w[development production].each do |env|
      task = config.fetch(env).fetch("extend_series")
      assert_equal "ExtendSeriesJob", task["class"]
      next_run = Fugit.parse(task["schedule"]).next_time(t("2026-12-15 03:18")).to_t
      assert_equal t("2026-12-16 03:17"), next_run.in_time_zone
    end
  end
end
