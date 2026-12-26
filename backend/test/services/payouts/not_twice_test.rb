require "test_helper"

# A payout that Airwallex may have made, or that another staff member has just sent, isn't sent a second time. Daniel asks
# for his S$1,399.56 on Sat 12 Dec 2026; staff approve the list on Sun 13 Dec, 10 am. More of sending is in
# sending_test.rb.
class PayoutsNotTwiceTest < ActiveSupport::TestCase
  include IdsChecked
  include ActiveJob::TestHelper

  def saturday = t("2026-12-12 08:45")
  def sunday = t("2026-12-13 10:00")
  def staff = users(:lisa)
  def approve = Payouts::Approve.new(staff: staff, now: Time.current).call.sole

  setup do
    StaffMember.create!(email: "lisa@hicoach.app", user: staff, approves_payouts: true)
    travel_to(saturday) { Coach::Withdraw.new(coach_profiles(:daniel), now: saturday).call }
  end

  test "a payout Airwallex has been out of reach for, for two days, still waits: nobody is told it failed, and it goes out once" do
    with_payments do |fake|
      payout = travel_to(sunday) { approve }
      fake.down = true
      [ 1.minute, 25.hours, 2.days ].each { |later| travel_to(sunday + later) { SendPayoutJob.perform_now(payout.id) } }
      assert_equal "starting", payout.reload.status
      assert_empty Notification.where(kind: "payout_failed")

      fake.down = false
      2.times { travel_to(sunday + 2.days + 5.minutes) { PayoutsJob.perform_now } }
      assert_equal [ 139_956 ], fake.payouts.values.map { _1[:amount_cents] }
    end
  end

  test "another staff member's payout is made and fails while the list is being approved: it is on the list again, not sent by the old one" do
    with_payments do |fake|
      travel_to(sunday)
      others = nil
      fake.define_singleton_method(:balance_cents) { super().tap { others&.call } }
      others = lambda do
        others = nil
        first = approve
        fake.refuse_payout = true
        SendPayoutJob.perform_now(first.id)
        fake.refuse_payout = false
        assert_equal "failed", first.reload.status
      end
      assert_equal Payouts::Approve::CHANGED, assert_raises(Admin::Refused) { approve }.message
      assert_equal 1, Payout.count
      assert_equal 1, Payouts::List.due_count(Time.current)
    end
  end
end
