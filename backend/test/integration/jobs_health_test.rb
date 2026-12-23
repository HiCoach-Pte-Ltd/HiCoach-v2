require "test_helper"

class JobsHealthTest < ActionDispatch::IntegrationTest
  # The jobs' tables are in a database of their own, which the tests don't have. They are made here, inside the
  # test's transaction, and are gone after it.
  setup do
    travel_to t("2026-12-23 10:00")
    ActiveRecord::Schema.verbose = false
    load Rails.root.join("db/queue_schema.rb")
    SolidQueue::Process.reset_column_information
    SolidQueue::ReadyExecution.reset_column_information
    %w[Supervisor(fork) Dispatcher Scheduler Worker].each_with_index { |kind, n| part(kind, n) }
  end

  test "says the jobs are running while every part has been heard from" do
    get "/up/jobs"
    assert_response :ok
    assert_equal "Jobs are running.", response.body
  end

  test "says they are not when one part has gone quiet, and again that they are once it is back" do
    scheduler = SolidQueue::Process.find_by!(kind: "Scheduler")
    scheduler.update!(last_heartbeat_at: 6.minutes.ago)
    get "/up/jobs"
    assert_response :service_unavailable
    assert_equal "Jobs are not running.", response.body

    part("Scheduler", 9)
    get "/up/jobs"
    assert_response :ok
  end

  test "says they are not when nothing is running at all" do
    SolidQueue::Process.delete_all
    get "/up/jobs"
    assert_response :service_unavailable
  end

  test "says they are not when a job has waited more than 15 minutes, and not for one that has just come" do
    waiting(14.minutes.ago)
    get "/up/jobs"
    assert_response :ok

    waiting(16.minutes.ago)
    get "/up/jobs"
    assert_response :service_unavailable
  end

  private
    def part(kind, number)
      SolidQueue::Process.create!(kind: kind, name: "#{kind}-#{number}", pid: number, last_heartbeat_at: Time.current)
    end

    def waiting(since)
      job = SolidQueue::Job.insert!({ queue_name: "default", class_name: "CardChargesJob", created_at: since, updated_at: since })
      SolidQueue::ReadyExecution.insert!({ job_id: job.first["id"], queue_name: "default", priority: 0, created_at: since })
    end
end
