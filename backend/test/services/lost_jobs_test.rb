require "test_helper"

# A job the machine died under, or an old worker didn't know, is run once more, and a second time is reported (LostJobs).
class LostJobsTest < ActiveSupport::TestCase
  # The jobs' tables are in a database of their own, which the tests don't have: made here, gone after the test.
  setup do
    ActiveRecord::Schema.verbose = false
    # Before the clock is set: loading refuses when a migration is dated a day or more after "now".
    load Rails.root.join("db/queue_schema.rb")
    travel_to t("2026-12-23 10:00")
    [ SolidQueue::Job, SolidQueue::FailedExecution, SolidQueue::ReadyExecution, SolidQueue::Process ].each(&:reset_column_information)
  end

  def job = SolidQueue::Job.order(:id).last

  def lost(with: SolidQueue::Processes::ProcessPrunedError.new(5.minutes.ago))
    SolidQueue::ReadyExecution.delete_all
    SolidQueue::FailedExecution.create!(job: job, exception: with)
  end

  test "a push cut short is run again as it was, once; cut short again, it is reported once and left" do
    SolidQueue::Job.enqueue(PushJob.new("n1", "d1"))
    lost
    assert_no_error_reported { 2.times { LostJobs.run_again } }
    assert_equal [ job ], SolidQueue::ReadyExecution.all.map(&:job)
    assert_equal 0, SolidQueue::FailedExecution.count
    again = ActiveJob::Base.deserialize(job.arguments).tap { _1.send(:deserialize_arguments_if_needed) }
    assert_equal [ PushJob, %w[n1 d1] ], [ again.class, again.arguments ]

    lost
    assert_error_reported(RuntimeError) { LostJobs.run_again }
    assert_no_error_reported { LostJobs.run_again }
    assert_equal [ 0, 1 ], [ SolidQueue::ReadyExecution.count, SolidQueue::FailedExecution.count ]
  end

  def worker(started) = SolidQueue::Process.create!(kind: "Worker", pid: 1, name: "w#{started.to_i}", last_heartbeat_at: Time.current,
                                                     created_at: started)

  test "a job the old worker didn't know in a release runs again once only new workers are left" do
    SolidQueue::Job.enqueue(PushJob.new("n1", "d1"))
    old = worker(1.hour.ago)
    lost(with: SolidQueue::Job::ClassMissingError.new("PushJob"))
    travel 2.minutes
    worker(Time.current)
    LostJobs.run_again
    assert_equal 0, SolidQueue::ReadyExecution.count, "the old worker could take it again"

    old.destroy!
    LostJobs.run_again
    assert_equal [ 1, 0 ], [ SolidQueue::ReadyExecution.count, SolidQueue::FailedExecution.count ]
  end

  test "a job that failed by itself, or was lost more than a day ago, is left" do
    SolidQueue::Job.enqueue(PushJob.new("n1", "d1"))
    worker(1.hour.ago)
    lost(with: ArgumentError.new("boom"))
    LostJobs.run_again
    assert_equal 1, SolidQueue::FailedExecution.count

    SolidQueue::FailedExecution.delete_all
    lost.update!(created_at: 25.hours.ago)
    LostJobs.run_again
    assert_equal [ 0, 1 ], [ SolidQueue::ReadyExecution.count, SolidQueue::FailedExecution.count ]
  end

  test "a failed job is deleted after 30 days, with what it was asked to do; a newer one and one still waiting stay" do
    2.times { |n| SolidQueue::Job.enqueue(PushJob.new("n#{n}", "d1")) }
    old, newer = SolidQueue::Job.order(:id).to_a
    [ [ old, 31 ], [ newer, 29 ] ].each do |failed, days|
      SolidQueue::ReadyExecution.where(job: failed).delete_all
      SolidQueue::FailedExecution.create!(job: failed, exception: ArgumentError.new("boom"), created_at: days.days.ago)
    end
    SolidQueue::Job.enqueue(PushJob.new("n2", "d1"))
    waiting = job
    waiting.update!(created_at: 31.days.ago)

    eval YAML.load_file(Rails.root.join("config/recurring.yml")).dig("production", "clear_failed_jobs", "command")
    assert_equal [ newer, waiting ], SolidQueue::Job.order(:id).to_a
    assert_equal [ newer ], SolidQueue::FailedExecution.all.map(&:job)
  end
end
