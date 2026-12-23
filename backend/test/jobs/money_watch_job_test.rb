require "test_helper"

# Staff hear that Airwallex can't be reached (MoneyWatchJob): not at the first failure, and again each hour it lasts.
class MoneyWatchJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "with Airwallex down it tries again ten minutes later, then reports it" do
    with_payments do |fake|
      assert_no_error_reported { MoneyWatchJob.perform_now }
      assert_enqueued_jobs 0

      fake.down = true
      assert_no_error_reported { MoneyWatchJob.perform_now }
      assert_enqueued_jobs 1, only: MoneyWatchJob
      report = assert_error_reported(Payments::Unavailable) { perform_enqueued_jobs }
      assert_includes report.context[:what_it_means], "Airwallex can't be reached"
      assert_enqueued_jobs 0
    end
  end

  test "with payments off there is nothing to ask" do
    assert_no_error_reported { MoneyWatchJob.perform_now }
    assert_enqueued_jobs 0
  end
end
