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

  # Ravi Nair has a lesson with Daniel on Mon 14 Dec at 7:00 pm: his lesson reminder is due on Sat 12 Dec
  # at 7:00 pm, Daniel's briefing on Sun 13 Dec at 8:00 pm.
  test "sends the student's lesson reminder and the coach's 8 pm briefing, a few seconds past the minute" do
    give_phone(users(:ravi_nair))
    give_phone(users(:daniel))

    with_push do |fake|
      travel_to(t("2026-12-12 19:00:07")) { perform_enqueued_jobs(only: ScheduledPushJob) { LapseRequestsJob.perform_now } }
      travel_to(t("2026-12-13 20:00:07")) { perform_enqueued_jobs(only: ScheduledPushJob) { LapseRequestsJob.perform_now } }

      assert_equal [ [ users(:ravi_nair).id, "Lesson reminder" ], [ users(:daniel).id, "Daily briefing" ] ],
                   fake.sent.map { [ _1.first.user_id, _1.last.title ] }
    end
  end

  test "a fault in one reminder run leaves the others to run" do
    give_phone(users(:daniel))

    with_push do |fake|
      Reminders::Coming.stub(:new, ->(**) { raise ArgumentError }) do
        reports = capture_error_reports(ArgumentError) do
          travel_to(t("2026-12-13 20:00")) { perform_enqueued_jobs(only: ScheduledPushJob) { LapseRequestsJob.perform_now } }
        end
        assert_equal [ "Reminders::Coming" ], reports.map { _1.context[:run_failed] }, "staff hear of it"
      end

      assert_equal [ "Daily briefing" ], fake.sent.map { _1.last.title }
    end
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
