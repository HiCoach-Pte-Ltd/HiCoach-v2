require "test_helper"

# Accounts nobody has signed in to for 3 years are emailed, and closed 30 days later (docs/data-retention.md,
# "Inactive accounts"; Identity::Inactive). Sarah Koh was last seen on 1 Dec 2023 and everybody else
# yesterday. It is Sat 12 Dec 2026, 8:45 am.
module Identity
  class InactiveTest < ActiveJob::TestCase
    include ActionMailer::TestHelper

    def now = t("2026-12-12 08:45")
    def closing_day = now + 30.days
    def sarah = users(:sarah_koh)
    def run_at(time) = travel_to(time) { Inactive.run(now: time) }

    setup do
      travel_to now
      User.update_all(last_seen_at: now - 1.day)
      sarah.update_columns(last_seen_at: t("2023-12-01 10:00"), inactive_told_at: nil)
    end

    test "she is emailed once, and closed 30 days later when there is still no sign-in" do
      perform_enqueued_jobs { assert_equal({ emailed: 1, closed: 0 }, run_at(now)) }
      mail = ActionMailer::Base.deliveries.sole
      assert_equal [ [ sarah.email ], "Your HiCoach account closes on 11 Jan 2027 unless you sign in" ], [ mail.to, mail.subject ]
      [ mail.text_part, mail.html_part ].each do |part|
        text = CGI.unescapeHTML(part.body.to_s).squish
        assert_includes text, "Hi Sarah,"
        assert_includes text, "Nobody has signed in to your HiCoach account for 3 years, so it will be closed on 11 Jan 2027."
        assert_match(%r{There is nothing else to do\..{0,90}https://hicoach\.app/sign-in.*If you don't sign in}, text)
        assert_includes text, "Chat messages are deleted 2 years after they were sent."
      end

      assert_no_enqueued_emails do
        assert_equal({ emailed: 0, closed: 0 }, run_at(now + 1.day))
        assert_equal({ emailed: 0, closed: 0 }, run_at(closing_day - 1.minute))
        assert_equal({ emailed: 0, closed: 1 }, run_at(closing_day))
      end
      assert_equal closing_day, sarah.reload.closed_at
      assert Inactive.closed?(sarah)
      assert_equal({ emailed: 0, closed: 0 }, run_at(closing_day + 1.day))
    end

    test "an account staff switched off after the email isn't closed for being unused" do
      run_at(now)
      sarah.reload.update_columns(switched_off_at: now + 5.days)
      travel_to(closing_day) { assert_not CloseAccount.new(sarah.reload, now: closing_day).close_inactive! }
      assert_nil sarah.reload.closed_at
    end

    test "a person who signs in after the email keeps the account, and the 3 years start again" do
      run_at(now)
      travel_to(now + 5.days) { sarah.reload.seen! }
      assert_equal({ emailed: 0, closed: 0 }, run_at(closing_day + 1.day))
      assert_nil sarah.reload.closed_at

      User.where.not(id: sarah.id).update_all(last_seen_at: now + 3.years)
      assert_equal 0, run_at(now + 5.days + 3.years - 1.minute)[:emailed]
      assert_equal 1, run_at(now + 5.days + 3.years + 1.minute)[:emailed]
    end

    test "3 years less a day is left alone, and an account never used counts from the day it was made" do
      sarah.update_columns(last_seen_at: now - 3.years + 1.day)
      assert_equal 0, run_at(now)[:emailed]
      sarah.update_columns(last_seen_at: nil, created_at: now - 3.years - 1.day)
      assert_equal 1, run_at(now)[:emailed]
    end

    test "an account moved from the old app counts from the day it was moved" do
      sarah.update_columns(last_seen_at: nil, created_at: t("2022-01-01 10:00"))
      record = V1Import.create!(v1_table: "users", v1_id: SecureRandom.uuid, v2_table: "users", v2_id: sarah.id, created_at: now - 1.year)
      # A row for something that was not moved has no v2 id, and changes nothing for anyone.
      V1Import.create!(v1_table: "users", v1_id: SecureRandom.uuid, skip_reason: "deleted", created_at: now - 1.year)
      assert_equal 0, run_at(now)[:emailed]
      record.update_columns(created_at: now - 3.years - 1.day)
      assert_equal 1, run_at(now)[:emailed]
    end

    test "unused credit: no email while it lasts, and credit that arrives after the email stops the closing" do
      credit = give_credit(sarah, 60)
      assert_equal 0, run_at(now)[:emailed]
      credit.destroy!
      assert_equal 1, run_at(now)[:emailed]

      give_credit(sarah, 60)
      assert_equal 0, run_at(closing_day)[:closed]
      assert_nil sarah.reload.closed_at
    end

    test "a coach with money in the wallet is left alone" do
      users(:daniel).update_columns(last_seen_at: t("2023-12-01 10:00"))
      sarah.update_columns(last_seen_at: now)
      assert_operator Coach::Wallet.available_cents(coach_profiles(:daniel), now), :>, 0
      assert_equal({ emailed: 0, closed: 0 }, run_at(now))
    end

    test "an account staff switched off is closed after 3 years, with no email, and one off for less or switched on again isn't" do
      calendar = CalendarConnection.create!(user: sarah, google_account: "sarah.koh@gmail.example", access_token: "at", refresh_token: "rt")
      sarah.update_columns(switched_off_at: now - 3.years)
      assert_no_enqueued_emails do
        assert_equal({ emailed: 0, closed: 0 }, run_at(now - 1.minute))
        assert_equal({ emailed: 0, closed: 1 }, run_at(now))
        assert_equal({ emailed: 0, closed: 0 }, run_at(now + 1.day))
      end
      assert_equal [ now, now - 3.years, nil ], sarah.reload.values_at(:closed_at, :switched_off_at, :encrypted_password)
      assert_not CalendarConnection.exists?(calendar.id)

      sarah.update_columns(closed_at: nil, switched_off_at: nil, last_seen_at: now)
      assert_equal({ emailed: 0, closed: 0 }, run_at(now + 1.day))
    end

    test "an account that came from the old app switched off counts from the day it was moved" do
      sarah.update_columns(switched_off_at: now - 5.years)
      record = V1Import.create!(v1_table: "users", v1_id: SecureRandom.uuid, v2_table: "users", v2_id: sarah.id, created_at: now - 1.day)
      assert_equal 0, run_at(now)[:closed]
      record.update_columns(created_at: now - 3.years - 1.day)
      assert_equal 1, run_at(now)[:closed]
    end

    test "a switched-off account with unused credit, a coach with money in the wallet and staff aren't closed" do
      give_credit(sarah, 60)
      sarah.update_columns(switched_off_at: now - 4.years)
      ben = coach_profiles(:new_coach)
      ben.user.update_columns(switched_off_at: now - 4.years)
      taught = Lesson.create!(coach_profile: ben, sport: sports(:tennis), learner: learners(:marcus), payer: users(:marcus), status: "completed", rate_cents: 8000,
                              starts_at: now - 5.days, ends_at: now - 5.days + 1.hour, created_via: "student_booking", cancellation_window_hours: 24)
      earned = CoachEarning.create!(coach_profile: ben, lesson: taught, source: "lesson_charge", amount_cents: 7612, earned_at: taught.ends_at)
      assert_equal 0, run_at(now)[:closed]
      CreditBatch.where(payer: sarah).destroy_all
      StaffMember.create!(email: "sarah@hicoach.app", user: sarah)
      assert_equal 0, run_at(now)[:closed]
      assert_empty ben.withdrawals

      earned.destroy!
      assert_equal 1, run_at(now)[:closed]
      assert Access.closed?(ben.user.reload)
    end

    test "an account that is switched off, already closed or on the staff list gets no email" do
      sarah.update_columns(switched_off_at: now)
      assert_equal 0, run_at(now)[:emailed]
      sarah.update_columns(switched_off_at: nil, closed_at: now)
      assert_equal 0, run_at(now)[:emailed]
      sarah.update_columns(closed_at: nil)
      StaffMember.create!(email: "sarah@hicoach.app", user: sarah)
      assert_equal 0, run_at(now)[:emailed]
    end

    test "with no way to send email nobody is told and nobody is closed" do
      run_at(now)
      Emails.stub(:on?, false) { assert_equal({ emailed: 0, closed: 0 }, run_at(closing_day)) }
      assert_nil sarah.reload.closed_at
    end

    test "an email that can't be sent starts nothing: she is tried again the next day" do
      failing = ->(*, **) { raise Net::SMTPServerBusy, "try later" }
      InactiveMailer.stub(:closing, failing) do
        assert_equal 1, capture_error_reports(Net::SMTPServerBusy) { assert_equal 0, run_at(now)[:emailed] }.size
      end
      assert_nil sarah.reload.inactive_told_at
      assert_emails(1) { assert_equal 1, run_at(now + 1.day)[:emailed] }
      assert_equal 0, run_at(closing_day)[:closed]
      assert_equal 1, run_at(closing_day + 1.day)[:closed]
    end

    test "a login with no email address, and the test site's made-up people, can't be told, so they are never closed" do
      sarah.update_columns(email: "")
      assert_no_emails { assert_equal 0, run_at(now)[:emailed] }
      sarah.update_columns(email: "sarah.koh@example.sg")
      Emails.stub(:sample?, true) { assert_no_emails { assert_equal 0, run_at(now)[:emailed] } }
      assert_nil sarah.reload.inactive_told_at
    end

    test "one account that fails is reported, and the next is still emailed" do
      other = User.create!(name: "Tom Lee", email: "tom.lee@example.sg", roles: %w[student])
      other.update_columns(last_seen_at: t("2023-12-01 10:00"))
      real = CloseAccount.method(:new)
      failing = lambda do |user, **more|
        raise "something new" if user.id == sarah.id

        real.call(user, **more)
      end
      CloseAccount.stub(:new, failing) do
        reports = capture_error_reports(RuntimeError) { run_at(now) }
        assert_equal [ "User #{sarah.id}" ], reports.map { _1.context[:inactive_account] }
      end
      assert_nil sarah.reload.inactive_told_at
      assert_equal now, other.reload.inactive_told_at
    end
  end
end
