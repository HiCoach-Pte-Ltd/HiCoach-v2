require "test_helper"

# The email to staff when somebody is reported (ReportAlert, every 15 minutes by ReportAlertJob).
class ReportAlertTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup { ENV["REPORTS_EMAIL"] = "alerts@hicoach.app" }
  teardown { ENV.delete("REPORTS_EMAIL") }

  def at(time) = t("2026-12-12 #{time}")

  def chat_report(time)
    chat = Conversation.find_or_create_by!(coach_profile: coach_profiles(:daniel), person: users(:lisa))
    ChatReport.create!(conversation: chat, reporter: users(:lisa), reported_by: "student", reason: "Rude words", created_at: at(time))
  end

  def profile_report(time)
    ProfileReport.create!(coach_profile: coach_profiles(:daniel), reporter: users(:lisa), reason: "Not him", created_at: at(time))
  end

  def run_at(time)
    travel_to at(time)
    perform_enqueued_jobs { ReportAlertJob.perform_now }
  end

  test "says how many of each and where to read them, and no name or anything anybody wrote" do
    2.times { chat_report("08:30") }
    profile_report("08:31")
    assert_emails(1) { run_at("08:42") }

    mail = ActionMailer::Base.deliveries.last
    assert_equal [ [ "alerts@hicoach.app" ], "HiCoach: a new report is waiting" ], [ mail.to, mail.subject ]
    assert_includes mail.text_part.to_s, "2 chats were reported. Open the reports: #{WebAddress.base}/admin/chats?view=reported"
    assert_includes mail.text_part.to_s, "1 coach's profile was reported."
    [ "Rude", "Not him", "Lisa", "Daniel" ].each { assert_no_match(/#{_1}/i, mail.to_s) }
  end

  test "every report is told once, whenever in its 15 minutes the job starts, and nothing new means no email" do
    chat_report("08:41:30")
    assert_no_emails { run_at("08:42") }
    assert_emails(1) { run_at("09:03") }
    assert_no_emails { run_at("09:12") }
  end

  test "one dealt with already isn't told" do
    chat_report("08:30").update!(dealt_with_at: at("08:35"), dealt_with_by: users(:nina))
    assert_no_emails { run_at("08:42") }
  end

  test "with no address set it goes to HiCoach's own, but the test site sends none" do
    ENV.delete("REPORTS_EMAIL")
    chat_report("08:30")
    assert_emails(1) { run_at("08:42") }
    assert_equal [ "hello@hicoach.app" ], ActionMailer::Base.deliveries.last.to

    chat_report("08:45")
    ENV["HICOACH_STAGING"] = "1"
    assert_no_emails { run_at("08:57") }
  ensure
    ENV.delete("HICOACH_STAGING")
  end
end
