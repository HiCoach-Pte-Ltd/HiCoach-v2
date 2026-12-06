require "test_helper"

class PasswordResetCodeJobTest < ActiveJob::TestCase
  test "the requested email is not written to the log" do
    assert_not PasswordResetCodeJob.log_arguments?

    log = StringIO.new
    old_logger = ActiveJob::Base.logger
    ActiveJob::Base.logger = ActiveSupport::TaggedLogging.new(Logger.new(log))
    perform_enqueued_jobs { PasswordResetCodeJob.perform_later("nobody@example.sg") }
    assert_match "PasswordResetCodeJob", log.string
    assert_no_match "nobody@example.sg", log.string
  ensure
    ActiveJob::Base.logger = old_logger
  end
end
