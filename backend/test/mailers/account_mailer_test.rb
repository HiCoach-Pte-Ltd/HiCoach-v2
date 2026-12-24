require "test_helper"

class AccountMailerTest < ActionMailer::TestCase
  test "the email goes to the old address, names no new one, and renders both parts" do
    mail = AccountMailer.email_changed("old@example.sg", "Lisa Moh")
    assert_equal [ "old@example.sg" ], mail.to
    assert_equal "Your HiCoach sign-in email was changed", mail.subject
    [ mail.text_part.body.to_s, mail.html_part.body.to_s ].each do |body|
      assert_includes body, "Hi Lisa,"
      assert_includes body, "changed by HiCoach staff"
      assert_includes body, Emails::HELP
      assert_not_includes body, "new@"
    end
  end
end
