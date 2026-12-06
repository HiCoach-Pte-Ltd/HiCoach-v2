require "test_helper"

class PasswordResetMailerTest < ActionMailer::TestCase
  test "the code email" do
    mail = PasswordResetMailer.code_email(users(:daniel), "012345")

    assert_equal "Your HiCoach code", mail.subject
    assert_equal [ "daniel@example.sg" ], mail.to
    assert_equal [ "hello@hicoach.app" ], mail.from
    text = "Your HiCoach code is 012345. It works for 15 minutes. If you didn't ask for it, you can ignore this email."
    assert_includes mail.text_part.body.to_s, text
    assert_includes mail.html_part.body.to_s, "012345"
    assert_includes mail.html_part.body.to_s, "It works for 15 minutes."
  end

  test "the sender comes from MAIL_FROM when it is set" do
    ENV["MAIL_FROM"] = "HiCoach <codes@hicoach.app>"
    mail = PasswordResetMailer.code_email(users(:daniel), "123456")
    assert_equal [ "codes@hicoach.app" ], mail.from
  ensure
    ENV.delete("MAIL_FROM")
  end
end
