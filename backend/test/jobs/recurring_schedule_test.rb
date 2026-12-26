require "test_helper"
require "fugit"

# The timer that starts the jobs (Solid Queue's scheduler) takes one database connection for each
# job due in the same minute (max_connections in config/database.yml). With the 5 it had then, on the
# test site up to 9 were due together; a job that waited more than 5 seconds for a connection lost
# that run (292 times from 9 to 10 Dec 2026). So config/recurring.yml keeps the jobs apart.
class RecurringScheduleTest < ActiveSupport::TestCase
  test "no more than 3 jobs start in the same minute, in development and production" do
    config = YAML.load_file(Rails.root.join("config/recurring.yml"))
    midnight = t("2026-12-15 00:00").utc
    %w[development production].each do |env|
      crons = config.fetch(env).transform_values { Fugit.parse(_1.fetch("schedule")) }
      due_at = ->(minute) { crons.select { |_, cron| cron.match?(midnight + minute.minutes) }.keys }
      busiest = (0...24 * 60).max_by { due_at.(_1).size }

      assert_operator due_at.(busiest).size, :<=, 3,
                      "#{env}, #{(midnight + busiest.minutes).in_time_zone.strftime('%H:%M')}: #{due_at.(busiest).join(', ')}"
    end
  end

  test "docs/deploy/live.md lists every timed job, and which are on Timed work" do
    jobs = YAML.load_file(Rails.root.join("config/recurring.yml")).fetch("production")
    page = Rails.root.join("../docs/deploy/live.md").read[/^### Every timed job$.*?(?=^##)/m]
    rows = page.scan(/^\| `(\w+)` \|.*\| (Yes)? ?\|$/).to_h
    assert_equal jobs.keys.sort, rows.keys.sort
    assert_equal jobs.select { |_, job| Admin::TimedWork::JOBS.key?(job["class"]) }.keys.sort, rows.compact.keys.sort
  end
end
