require "test_helper"

# Money that comes long after a lesson was booked still uses the lesson's own fee (spec, "Changing the fee":
# "Every later sum about that lesson ... uses its own fee: ... a card that is charged again"). The first fee is
# in force when Sarah Koh books S$80 lessons with Daniel; from Tue 5 Jan 2027 it is 5% + S$2. On S$80 the coach
# receives S$76.12 at the first fee and S$74 at the new one.
class Fees::PaidLateAcrossAChangeTest < ActiveSupport::TestCase
  def daniel = coach_profiles(:daniel)
  def sarah = users(:sarah_koh)
  def after = t("2027-01-08 09:00")
  def earned(lesson) = daniel.coach_earnings.where(lesson: lesson).pluck(:amount_cents)

  setup do
    travel_to t("2026-12-22 10:00")
    Fee.create!(percent_hundredths: 500, flat_cents: 200, package_flat_cents: 100, package_hour_cents: 75, starts_at: t("2027-01-05 00:00"))
    give_card(sarah)
  end

  # Booked before the change.
  def book(starts, **attributes)
    travel_to t("2026-12-22 10:00")
    create_confirmed(learner: :sarah_koh, starts_at: t(starts), ends_at: t(starts) + 1.hour, **attributes)
  end

  # The lesson ended before the change with a card that said no.
  def unpaid(fake, starts = "2027-01-04 20:00")
    lesson = book(starts)
    fake.decline_with = "issuer_declined"
    travel_to lesson.ends_at + 1.minute
    CardChargesJob.perform_now
    fake.decline_with = nil
    lesson.reload.unpaid_charge
  end

  def approver
    StaffMember.create!(email: "lisa@hicoach.app", user: users(:lisa), approves_payouts: true)
    users(:lisa)
  end

  test "an unpaid lesson from before the change, paid by card after it, pays the coach at the lesson's fee" do
    with_payments do |fake|
      owed = unpaid(fake)
      assert_equal [ 8000, [] ], [ owed.amount_cents, earned(owed.lesson) ]
      Payments::Unpaid.pay(sarah, now: after)
      assert_equal [ [ 8000 ], [ 7612 ] ], [ fake.captured.map(&:last), earned(owed.lesson) ]
    end
  end

  test "so it does when HiCoach covers the coach, or staff mark it paid to HiCoach, after the change" do
    with_payments do |fake|
      staff = approver
      covered = unpaid(fake, "2027-01-04 18:00")
      marked = unpaid(fake, "2027-01-04 20:00")
      travel_to after
      Payments::Unpaid.cover(covered, by: staff, now: after)
      Payments::Unpaid.mark_paid(marked, to: "hicoach", by: staff, now: after)
      assert_equal [ [ 7612 ], [ 7612 ] ], [ covered, marked ].map { earned(_1.lesson) }
    end
  end

  # Half an hour of credit, S$40 on the card and a S$30 distance charge: one card payment, so one fee.
  test "a lesson part credit and part card with a distance charge, booked before and charged after, has one fee, its own" do
    with_payments do |fake|
      give_credit(sarah, 30, source: "waiver")
      lesson = book("2027-01-08 10:00", surcharge_cents: 3000, surcharge_km: 5)
      travel_to t("2027-01-04 09:00")
      CardHoldsJob.perform_now
      travel_to t("2027-01-08 11:01")
      CardChargesJob.perform_now
      assert_equal [ 7000 ], fake.captured.map(&:last)
      assert_equal [ Fees.first.coach_receives_cents(7000) ], earned(lesson)
      # 3.6% of S$70 is S$2.52, and S$1.
      assert_equal [ 6648 ], earned(lesson)
    end
  end
end
