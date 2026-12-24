require "test_helper"

# The one email about credit moved from the old app that expires soon (Emails::MovedCredit; question Q88, waits for
# Joshua). Sarah Koh has 2 hours with Daniel from the old app that end on Mon 28 Dec 2026, 16 days after Sat 12 Dec.
class EmailsMovedCreditTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    travel_to t("2026-12-12 10:09")
    CreditBatch.where(expires_on: ..Date.new(2027, 3, 31)).destroy_all
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
  end

  def daniel = coach_profiles(:daniel)
  def sarah = users(:sarah_koh)
  def credit(minutes, ends = "2026-12-28", **more) = give_credit(sarah, minutes, expires_on: Date.iso8601(ends), source: "moved", **more)
  def emails = ActionMailer::Base.deliveries
  def notices = Notification.where(kind: "credit_ends_soon", user: sarah)
  def words(mail) = mail.text_part.body.to_s.squish

  # The hourly job at that time, the job that sends missed emails, and everything they queue.
  def run_at(time, only: nil)
    travel_to t(time)
    perform_enqueued_jobs(only: only) { PackageCreditsJob.perform_now }
    perform_enqueued_jobs(only: only) { Emails::Missed.new(now: Time.current).call }
  end

  # All that is queued, and what that queues in turn.
  def send_all = (perform_enqueued_jobs while enqueued_jobs.any?)

  def book(starts_at, minutes)
    create_confirmed(learner: :sarah_koh, starts_at: t(starts_at), ends_at: t(starts_at) + minutes.minutes)
  end

  test "14 days before: one email, with the notice's words and the coach's times" do
    credit(120)
    run_at "2026-12-13 10:09"
    assert_empty emails
    run_at "2026-12-14 10:09"
    mail = emails.sole
    assert_equal [ [ sarah.email ], "Your credit with Daniel expires soon" ], [ mail.to, mail.subject ]
    assert_includes words(mail), "2 h of your tennis credit with Daniel isn't booked yet and expires on Mon 28 Dec. Book by then to use it. The lesson itself can be later."
    assert_includes words(mail), "Book a lesson: https://hicoach.app/#{daniel.slug}"
    assert_includes words(mail), Emails.stop_url(sarah)
  end

  test "never a second email, whatever runs again, and none when it has ended" do
    credit(120)
    [ "2026-12-14 10:09", "2026-12-14 10:30", "2026-12-14 11:09", "2026-12-27 10:09", "2026-12-28 10:09", "2026-12-29 10:09" ].each { run_at _1 }
    assert_equal [ 1, 1 ], [ emails.size, notices.count ]
  end

  test "credit that isn't from the old app is told in the app only" do
    credit(120, source: "waiver")
    run_at "2026-12-14 10:09"
    run_at "2026-12-14 10:30"
    assert_equal [ 0, 1 ], [ emails.size, notices.count ]
  end

  test "moved credit that is all booked, beside other credit that isn't: no email" do
    credit(60, added_at: t("2026-11-01 09:00"))
    credit(60, source: "waiver", added_at: t("2026-12-01 09:00"))
    book("2026-12-20 09:00", 60)
    run_at "2026-12-14 10:09"
    assert_equal [ [ 60 ], [ nil ], 0 ], [ notices.map { _1.data["minutes_left"] }, notices.map { _1.data["moved"] }, emails.size ]
  end

  test "none to somebody who used it all up before, or between the notice and the email" do
    credit(60)
    credit(60, "2026-12-30")
    book("2026-12-20 09:00", 60)
    run_at "2026-12-14 10:09"
    assert_empty emails + notices
    run_at "2026-12-16 10:09", only: PackageCreditsJob
    assert_equal 1, notices.count
    book("2026-12-21 09:00", 60)
    send_all
    assert_empty emails
  end

  test "none once staff gave it a later last day, until 14 days before that one" do
    batch = credit(60)
    run_at "2026-12-14 10:09", only: PackageCreditsJob
    Admin::ExtendCredit.call(batch, to: Date.new(2027, 1, 20), reason: "Injured", by: users(:priya), now: Time.current)
    send_all
    assert_empty emails
    run_at "2027-01-06 10:09"
    assert_match "expires on Wed 20 Jan", words(emails.sole)
  end

  test "none to an address that can't be reached: stopped, switched off, closed or a made-up reviewer" do
    credit(60)
    { reminder_emails_stopped_at: Time.current, switched_off_at: Time.current, closed_at: Time.current, email: "ann@app-review.example" }.each do |column, value|
      was = sarah[column]
      sarah.update_columns(column => value)
      run_at "2026-12-14 10:09"
      assert_empty emails, column
      sarah.reload.update_columns(column => was)
      CreditBatch.update_all(ends_soon_told_for: nil)
      notices.delete_all
    end
    run_at "2026-12-14 10:09"
    assert_equal 1, emails.size, "she can be reached again"
  end

  test "an account that closes after the email was queued gets none" do
    credit(60)
    run_at "2026-12-14 10:09", only: PackageCreditsJob
    assert_equal 1, notices.where.not(emailed_at: nil).count
    sarah.update_columns(closed_at: Time.current)
    send_all
    assert_empty emails
  end

  test "a phone the notice reached: no email. A phone it didn't reach: the email" do
    credit(60)
    give_phone(sarah)
    with_push do |fake|
      run_at "2026-12-14 10:09", only: [ PackageCreditsJob, PushJob ]
      travel Emails::Urgent::PUSH_WAIT
      send_all
      assert_equal [ 1, 0 ], [ fake.sent.size, emails.size ]

      credit(60, "2026-12-29")
      fake.answer(Push::Result.failed("404 UNREGISTERED", gone: true))
      run_at "2026-12-15 10:09", only: [ PackageCreditsJob, PushJob ]
      travel Emails::Urgent::PUSH_WAIT
      send_all
      assert_match "expires on Tue 29 Dec", words(emails.sole)
    end
  end

  test "an email that leaves the next morning says today, not tomorrow" do
    credit(60, "2026-12-13")
    run_at "2026-12-12 19:09", only: PackageCreditsJob
    assert_match "expires tomorrow, Sun 13 Dec", notices.sole.body
    travel_to t("2026-12-13 06:00")
    send_all
    assert_match "expires today, Sun 13 Dec", words(emails.sole)
  end

  test "somebody who can't book is told the fact and not to book" do
    credit(60)
    BookingStop.create!(user: sarah, stopped_by: users(:priya), reason: "Two card disputes", stopped_at: Time.current)
    run_at "2026-12-14 10:09"
    text = words(emails.sole)
    assert_includes text, "Open HiCoach: https://hicoach.app/home"
    assert_no_match(/Book/, text)
  end
end
