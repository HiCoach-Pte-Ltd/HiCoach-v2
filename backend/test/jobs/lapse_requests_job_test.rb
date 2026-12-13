require "test_helper"
require "fugit"
require "minitest/mock"

class LapseRequestsJobTest < ActiveJob::TestCase
  test "lapses what is past its answer deadline at the time it runs" do
    travel_to(t("2026-12-15 17:00")) { LapseRequestsJob.perform_now }
    assert_equal "cancelled", lessons(:james_wu_request).reload.status
    assert_equal "lapsed", reschedule_requests(:alex_moves_sunday).reload.status
    assert_equal "waiting_for_coach", recurring_series(:sarah_koh_wednesdays).reload.status
  end

  test "reminds of what still waits after the lapses, never of a request that just lapsed" do
    give_phone(users(:daniel))

    with_push do |fake|
      travel_to(t("2026-12-15 17:00")) { perform_enqueued_jobs(only: ReminderPushJob) { LapseRequestsJob.perform_now } }

      assert_equal [ "A request is waiting for your answer", "Weekly lesson request from Sarah Koh, from Wed 16 Dec, 7:00 pm." ],
                   fake.sent.sole.last.then { [ _1.title, _1.body ] }
    end
  end

  test "a fault in the reminders leaves the lapses done and the job not failed" do
    Reminders::Run.stub(:new, ->(**) { raise ArgumentError }) do
      assert_nothing_raised { travel_to(t("2026-12-15 17:00")) { LapseRequestsJob.perform_now } }
    end

    assert_equal "cancelled", lessons(:james_wu_request).reload.status
  end

  test "a minute earlier nothing has lapsed for the 6:00 pm booking" do
    travel_to(t("2026-12-15 16:59")) { LapseRequestsJob.perform_now }
    assert_equal "waiting_for_coach", lessons(:james_wu_request).reload.status
  end

  test "runs every minute in development and production" do
    config = YAML.load_file(Rails.root.join("config/recurring.yml"))
    %w[development production].each do |env|
      task = config.fetch(env).fetch("lapse_requests")
      assert_equal "LapseRequestsJob", task["class"]
      next_run = Fugit.parse(task["schedule"]).next_time(t("2026-12-15 16:59:30")).to_t
      assert_equal t("2026-12-15 17:00"), next_run.in_time_zone
    end
  end
end
