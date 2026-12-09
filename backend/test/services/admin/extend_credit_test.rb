require "test_helper"

# Staff extending a batch of credit's expiry (spec, "Charging and credits", decided by Joshua on
# 9 Dec 2026): after the current date, at most a year from today, only before it expires, with a
# reason; the payer is told and no money moves.
class AdminExtendCreditTest < ActiveSupport::TestCase
  NOW = "2026-12-12 12:00"

  setup { @sam = User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: []) }

  # Lisa's 3 h of tennis with Daniel, last day Sun 31 Jan 2027 unless given.
  def batch(expires_on = Date.new(2027, 1, 31))
    @batch ||= CreditBatch.create!(payer: users(:lisa), coach_profile: coach_profiles(:daniel), sport: sports(:tennis),
                                   source: "package", minutes: 180, added_at: t("2026-11-01 10:00"), expires_on: expires_on)
  end

  def extend_to(date, reason: "Away for surgery in January", now: NOW)
    Admin::ExtendCredit.call(batch, to: date, reason: reason, by: @sam, now: t(now))
  end

  test "extending moves the date, keeps who, when and why, and tells the payer" do
    lesson = create_confirmed(learner: :chloe, payer: users(:lisa), status: "completed",
                              starts_at: t("2026-11-07 10:00"), ends_at: t("2026-11-07 11:00"))
    CreditUse.create!(credit_batch: batch, lesson: lesson, minutes: 60, status: "used")
    earnings = CoachEarning.count

    extension = extend_to(Date.new(2027, 2, 28))

    assert_equal Date.new(2027, 2, 28), batch.reload.expires_on
    assert_equal [ @sam, Date.new(2027, 1, 31), Date.new(2027, 2, 28), "Away for surgery in January" ],
                 [ extension.staff, extension.previous_expires_on, extension.expires_on, extension.reason ]
    told = Notification.where(user: users(:lisa), kind: "credit_extended").sole
    assert_equal({ "coach_name" => "Daniel Reyes", "sport_name" => "Tennis", "minutes_left" => 120,
                   "expires_on" => "2027-02-28", "previous_expires_on" => "2027-01-31" }, told.data)
    assert_not Notification.exists?(user: users(:daniel), kind: "credit_extended")
    assert_equal earnings, CoachEarning.count
  end

  test "credit can be extended on its last day, not after" do
    batch(Date.new(2026, 12, 12))
    extend_to(Date.new(2027, 1, 12), now: "2026-12-12 23:59")
    assert_equal Date.new(2027, 1, 12), batch.reload.expires_on

    @batch = nil
    expired = batch(Date.new(2026, 12, 11))
    error = assert_raises(Admin::Refused) { extend_to(Date.new(2027, 1, 12), now: "2026-12-12 00:01") }
    assert_equal "This credit expired on Fri 11 Dec 2026, so it can't be extended: the coach may already have been paid for it.",
                 error.message
    assert_equal Date.new(2026, 12, 11), expired.reload.expires_on
    assert_not CreditExtension.exists?(credit_batch: expired)
  end

  test "the new date is after the current one and at most a year from today" do
    assert_equal "Pick a day after Sun 31 Jan 2027.", assert_raises(Admin::Refused) { extend_to(Date.new(2027, 1, 31)) }.message
    assert_equal "Pick a day after Sun 31 Jan 2027.", assert_raises(Admin::Refused) { extend_to(Date.new(2027, 1, 1)) }.message
    assert_equal "Pick a day no later than Sun 12 Dec 2027.",
                 assert_raises(Admin::Refused) { extend_to(Date.new(2027, 12, 13)) }.message
    extend_to(Date.new(2027, 12, 12))
    assert_equal Date.new(2027, 12, 12), batch.reload.expires_on
  end

  test "a reason and a date are needed" do
    assert_equal "Write why the credit is extended.",
                 assert_raises(Admin::Refused) { extend_to(Date.new(2027, 2, 28), reason: "  ") }.message
    assert_equal "Pick the new last day.", assert_raises(Admin::Refused) { extend_to(nil) }.message
    assert_not CreditExtension.exists?
    assert_not Notification.exists?(kind: "credit_extended")
  end
end
