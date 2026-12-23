require "test_helper"

# An email waits for the mail server, up to hours (SendEmailJob). The account is asked about again as it leaves.
class ApplicationMailerTest < ActionMailer::TestCase
  include ActiveJob::TestHelper

  def marcus = users(:marcus)

  test "an email queued before the account was closed or switched off isn't sent after" do
    %i[closed_at switched_off_at].each do |shut|
      CodeMailer.password_changed(marcus).deliver_later
      marcus.update_columns(shut => Time.current)
      assert_no_emails { perform_enqueued_jobs }
      marcus.update_columns(shut => nil)
    end
  end

  test "an email to an open account is sent" do
    CodeMailer.password_changed(marcus).deliver_later
    assert_emails(1) { perform_enqueued_jobs }
  end
end
