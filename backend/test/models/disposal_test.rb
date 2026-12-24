require "test_helper"

# The proof that old data is deleted (docs/data-retention.md, "How it is carried out").
class DisposalTest < ActiveSupport::TestCase
  def now = t("2026-12-12 03:13")

  def lines = Disposal.order(:kind).pluck(:kind, :deleted)

  test "the daily clean-up writes down each kind and how many went, also when nothing was due" do
    travel_to(now) do
      2.times { |n| Notification.create!(user: users(:daniel), kind: "rain_before_lesson", created_at: now - (91 + n).days) }
      Notification.create!(user: users(:daniel), kind: "rain_before_lesson", created_at: now - 1.day)
      ClearOldRecordsJob.perform_now
    end

    assert_equal 2, lines.to_h.fetch("notices")
    assert_equal 0, lines.to_h.fetch("messages")
    assert_equal [ now ], Disposal.distinct.pluck(:created_at)
  end

  test "so do the other daily clean-ups of people's data" do
    AllowlistedJwt.create!(user: users(:lisa), jti: "ended", exp: now - 1.minute)
    AllowlistedJwt.create!(user: users(:daniel), jti: "open", exp: now + 1.day)
    InvitedStudent.create!(coach_profile: coach_profiles(:daniel), name: "Marcus Tan", mobile: "91234567", created_at: now - 90.days)
    EmailCode.create!(purpose: "password_reset", email: "lisa@example.sg", code_digest: "x", expires_at: now - 1.minute)
    google = CalendarConnection.create!(user: users(:lisa), provider: "google", google_account: "lisa@gmail.example", refresh_token: "r")
    google.calendar_busy_blocks.create!(starts_at: now - 27.hours, ends_at: now - 25.hours)
    travel_to(now) do
      AllowlistedJwt.sweep
      EmailCodes.sweep
      ClearInvitedStudentsJob.perform_now
      DayHoursJob.perform_now
    end

    assert_equal [ [ "calendar_busy_times", 1 ], [ "email_codes", 1 ], [ "ended_sign_ins", 1 ], [ "ended_web_sign_ins", 0 ], [ "invited_students", 1 ] ], lines
  end

  test "a line is kept for 1 year" do
    Disposal.record!({ notices: 5 }, at: now - 1.year - 1.day)
    Disposal.record!({ notices: 4 }, at: now - 1.year + 1.day)
    Disposal.record!({ notices: 3 }, at: now)

    assert_equal [ 4, 3 ], Disposal.order(:created_at).pluck(:deleted)
  end
end
