require "test_helper"

# What a student has left with a coach, and how it is said (spec, "Student side": "3 h of tennis
# credit, expires 1 Oct").
class CreditsTest < ActiveSupport::TestCase
  def now = t("2026-12-12 08:45")
  def daniel = coach_profiles(:daniel)
  def sarah = users(:sarah_koh)

  def credit(minutes, expires_on)
    CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "package", minutes: minutes,
                        added_at: t("2026-12-01 10:00"), expires_on: expires_on)
  end

  def balance(at: now)
    Credits.balance(payer_id: sarah.id, coach_profile_id: daniel.id, sport_id: sports(:tennis).id, now: at)
  end

  def line(**more) = Credits.line(balance, sport_name: "Tennis", now: now, **more)

  test "nothing left says nothing" do
    assert balance.none?
    assert_nil line
  end

  test "one batch: the hours and the day it expires, with the year when it isn't this year's" do
    this_year = credit(180, Date.new(2026, 12, 31))
    assert_equal "3 h of tennis credit, expires 31 Dec", line
    assert_equal "Sarah has 3 h of tennis credit left, expires 31 Dec", line(owner: "Sarah")

    this_year.update!(expires_on: Date.new(2027, 10, 1))
    assert_equal "3 h of tennis credit, expires 1 Oct 2027", line
  end

  test "several batches: the total, and the part that expires first" do
    credit(60, Date.new(2026, 12, 31))
    credit(90, Date.new(2027, 6, 30))
    assert_equal [ 150, Date.new(2026, 12, 31), 60 ], balance.to_h.values_at(:minutes, :expires_on, :expiring_minutes)
    assert_equal "2 h 30 min of tennis credit, 1 h expires 31 Dec", line
  end

  test "credit past its last day, and credit lessons have taken, is not counted" do
    credit(60, Date.new(2026, 12, 11))
    taken = credit(60, Date.new(2027, 6, 30))
    lesson = create_confirmed(learner: :marcus, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"))
    CreditUse.create!(credit_batch: taken, lesson: lesson, minutes: 45, status: "reserved")

    assert_equal 15, balance.minutes
    assert_equal 0, balance(at: t("2027-07-01 00:05")).minutes
  end
end
