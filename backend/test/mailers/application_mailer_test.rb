require "test_helper"

# An email waits for the mail server, up to hours (SendEmailJob). The account is asked about again as it leaves.
class ApplicationMailerTest < ActionMailer::TestCase
  include ActiveJob::TestHelper

  def marcus = users(:marcus)

  test "someone who started again with a closed account's email gets their emails" do
    marcus.update_columns(closed_at: 1.year.ago)
    again = User.create!(email: marcus.email, name: "Marcus", google_uid: "g-again")
    assert_emails(1) { perform_enqueued_jobs { CodeMailer.password_changed(again).deliver_later } }
    again.update_columns(switched_off_at: Time.current)
    assert_emails(0) { perform_enqueued_jobs { CodeMailer.password_changed(again).deliver_later } }
  end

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

  test "the email about a new password names the Google Calendar that still gets the lessons" do
    line = "Your lessons still go into the Google Calendar of lisa.moh@gmail.example. If that isn't yours, disconnect it in the same place."
    said = ->(user) { CodeMailer.password_changed(user).then { |mail| [ mail.text_part, mail.html_part ].map { CGI.unescapeHTML(_1.body.to_s) } } }
    calendar_connections(:lisa).update!(refresh_token: "r")
    said.call(users(:lisa)).each { assert_includes _1, line }
    said.call(marcus).each do |words|
      assert_includes words, "check that the WhatsApp number in HiCoach is still yours"
      refute_includes words, "Google Calendar"
    end
    calendar_connections(:lisa).lose_access!(Time.current)
    said.call(users(:lisa)).each { refute_includes _1, "Google Calendar" }
  end
end
