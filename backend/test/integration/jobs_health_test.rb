require "test_helper"

class JobsHealthTest < ActionDispatch::IntegrationTest
  # The jobs' tables are in a database of their own, which the tests don't have. They are made here, inside the
  # test's transaction, and are gone after it.
  setup do
    ActiveRecord::Schema.verbose = false
    # Before the clock is set: loading refuses when a migration is dated a day or more after "now".
    load Rails.root.join("db/queue_schema.rb")
    travel_to t("2026-12-23 10:00")
    SolidQueue::Process.reset_column_information
    SolidQueue::ReadyExecution.reset_column_information
    SolidQueue::RecurringExecution.reset_column_information
    SolidQueue::ClaimedExecution.reset_column_information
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

  test "the jobs are just back for 15 minutes after a stop of half an hour, not after a short one or while they run" do
    now = Time.current
    { "never ran" => [ [], false ], "running" => [ (0..60).to_a, false ], "back 3 minutes after 5 hours" => [ [ *0..3, *300..330 ], true ],
      "back 14 minutes after half an hour" => [ [ *0..14, *45..60 ], true ], "back 20 minutes" => [ [ *0..20, *300..330 ], false ],
      "stopped for 5 minutes" => [ [ *0..3, *9..60 ], false ], "running for the first time" => [ [ 0 ], true ] }.each do |what, (minutes_ago, back)|
      SolidQueue::RecurringExecution.delete_all
      minutes_ago.each { ran(now - _1.minutes) }
      ActiveJob::Base.stub(:queue_adapter_name, "solid_queue") { assert_equal back, JobsHealth.just_back?, what }
    end
  end

  test "a run of a job is slow once it has gone on for 10 minutes on a worker that is alive, while the jobs run" do
    worker = SolidQueue::Process.find_by!(kind: "Worker")
    slow = -> { ActiveJob::Base.stub(:queue_adapter_name, "solid_queue") { JobsHealth.slow?(CardHoldsJob) } }
    going("CardChargesJob", 1.hour.ago, worker)
    going("CardHoldsJob", 9.minutes.ago, worker)
    assert_not slow.call

    going("CardHoldsJob", 10.minutes.ago, worker)
    assert slow.call
    assert_not JobsHealth.slow?(CardHoldsJob), "with no queue of its own"

    # That worker was killed, and another one has taken over.
    worker.update!(last_heartbeat_at: 6.minutes.ago)
    part("Worker", 9)
    assert_not slow.call

    worker.update!(last_heartbeat_at: Time.current)
    SolidQueue::Process.find_by!(kind: "Scheduler").destroy!
    assert_not slow.call
  end

  private
    def going(job, since, worker)
      job = SolidQueue::Job.insert!({ queue_name: "default", class_name: job, created_at: since, updated_at: since })
      SolidQueue::ClaimedExecution.insert!({ job_id: job.first["id"], process_id: worker.id, created_at: since })
    end

    def ran(at)
      job = SolidQueue::Job.insert!({ queue_name: "default", class_name: "LapseRequestsJob", created_at: at, updated_at: at })
      SolidQueue::RecurringExecution.insert!({ job_id: job.first["id"], task_key: "lapse_requests", run_at: at, created_at: at })
    end

    def part(kind, number)
      SolidQueue::Process.create!(kind: kind, name: "#{kind}-#{number}", pid: number, last_heartbeat_at: Time.current)
    end

    def waiting(since)
      job = SolidQueue::Job.insert!({ queue_name: "default", class_name: "CardChargesJob", created_at: since, updated_at: since })
      SolidQueue::ReadyExecution.insert!({ job_id: job.first["id"], queue_name: "default", priority: 0, created_at: since })
    end
end
