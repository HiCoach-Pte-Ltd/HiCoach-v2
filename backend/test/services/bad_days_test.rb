require "test_helper"
require "support/bad_week"

# The bad days that would cost the most, acted out from start to finish in one week of lessons, a class, a package and
# payouts (BadWeek): nobody is charged twice, no money is lost or never taken, and nobody is told the same thing twice.
# test/slow/bad_days.rb has the other 126, run by hand. Each takes some seconds.
class BadDaysTest < ActiveSupport::TestCase
  include BadWeek

  test "Airwallex down for 26 hours over a hold falling due, a late cancellation and a package renewing" do
    run_week { |clock| @bank.down = clock >= t("2027-01-06 09:00") && clock < t("2027-01-07 11:00") }
    assert_empty wrong_books
  end

  test "Airwallex down for 26 hours over Sunday's payouts" do
    run_week { |clock| @bank.down = clock >= t("2027-01-10 10:20") && clock < t("2027-01-11 12:20") }
    assert_empty wrong_books
  end

  test "the jobs stopped for 3 hours over a lesson's end" do
    run_week(jobs_off: [ "2027-01-07 10:30", "2027-01-07 13:30" ])
    assert_empty wrong_books
  end

  # The other jobs that move money were each tried like this by hand, at every line they pass (#1031).
  test "a mistake in the code just after a payout is sent, and LostJobs runs the job again after a release" do
    ActiveRecord::Schema.verbose = false
    # In a database of its own, which the tests don't have. At today's date: loading refuses when a migration is dated a
    # day or more after "now".
    travel_back { load Rails.root.join("db/queue_schema.rb") }
    [ SolidQueue::Job, SolidQueue::FailedExecution, SolidQueue::ReadyExecution, SolidQueue::Process ].each(&:reset_column_information)
    again = []
    send = @bank.method(:send_payout)
    fail_once = ->(**asked) { send.call(**asked).tap { raise NoMethodError, "undefined method 'mistake' for nil" if again.empty? } }
    @queue.define_singleton_method(:enqueue) do |job|
      super(job)
    rescue NoMethodError => e
      SolidQueue::Job.enqueue(job)
      SolidQueue::FailedExecution.create!(job: SolidQueue::ReadyExecution.sole.tap(&:delete).job, exception: e)
      SolidQueue::Process.create!(kind: "Worker", pid: 1, name: "new", last_heartbeat_at: Time.current, created_at: 1.second.from_now)
      LostJobs.run_again
      again << SolidQueue::ReadyExecution.sole.job
      ActiveJob::Base.execute(again.last.arguments)
    end

    @bank.stub(:send_payout, fail_once) { run_week }
    assert_equal [ "SendPayoutJob" ], again.map(&:class_name)
    assert_empty wrong_books
  end

  # In the others no message ever arrives.
  test "Airwallex's messages all come twice, in the wrong order, and again days later" do
    Payments::Webhook.stub(:secret, "whsec") { run_week { every_message } }
    assert_empty wrong_books + @errors.all
  end
end
