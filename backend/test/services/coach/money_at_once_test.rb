require "test_helper"
require "support/own_connections"

# The coach's money when the same thing is done twice at the same moment: Withdraw tapped twice, two staff
# approving one Sunday list, and the hourly job running twice. Each has its own database connection, as for
# real, so this test runs outside a transaction and clears up after itself.
module Coach
  class MoneyAtOnceTest < ActiveSupport::TestCase
    include IdsChecked
    include OwnConnections

    self.use_transactional_tests = false

    def mei = coach_profiles(:mei)
    def withdrawals = Withdrawal.where(coach_profile_id: mei.id)

    setup do
      travel_to t("2026-12-12 08:45")
      @user = User.create!(email: "wei.ling@example.sg", name: "Wei Ling", password: "correct-horse", roles: %w[student admin])
      @learner = Learner.create!(name: "Wei Ling", user: @user)
    end

    teardown do
      finish_threads
      purchases = PackagePurchase.where(payer_id: @user.id)
      lessons = Lesson.where(payer_id: @user.id)
      CoachEarning.where(coach_profile_id: mei.id).delete_all
      CreditUse.where(lesson_id: lessons.select(:id)).delete_all
      CreditBatch.where(payer_id: @user.id).delete_all
      LessonEvent.where(lesson_id: lessons.select(:id)).delete_all
      Notification.where(user_id: [ @user.id, mei.user_id ]).delete_all
      lessons.delete_all
      purchases.delete_all
      Package.where(coach_profile_id: mei.id).delete_all
      Payout.where(withdrawal_id: withdrawals.select(:id)).delete_all
      withdrawals.delete_all
      CoachBankAccount.where(coach_profile_id: mei.id).delete_all
      StaffMember.where(user_id: @user.id).delete_all
      JobRun.delete_all # the job's own record of its run
      CoachStudent.where(payer_id: @user.id).delete_all
      @learner.delete
      @user.delete
    end

    def mei_earns(cents)
      CoachEarning.create!(coach_profile: mei, amount_cents: cents, source: "package_upfront", earned_at: t("2026-12-11 09:00"))
    end

    # Does it on two connections, both held up behind `busy` until each has got as far as it can. Returns
    # what each answered: :done, or the message it was refused with.
    def twice(busy, waiting)
      go = gate
      held = Queue.new
      blocker = on_its_own_connection do
        busy.call do
          held << true
          go.pop
        end
      end
      assert held.pop(timeout: 5), "the lock was never taken"
      answers = Queue.new
      both = 2.times.map do
        on_its_own_connection do
          yield
          answers << :done
        rescue ::Requests::Refused, Admin::Refused => e
          answers << e.message
        end
      end
      wait_until("both wait for the lock") { waiting.call == 2 }
      go << true
      assert [ blocker, *both ].all? { _1.join(15) }, "something is still waiting for a lock"
      assert_equal [ :done ] * 3, [ blocker, *both ].map(&:value)
      2.times.map { answers.pop }
    end

    def behind_meis_lock(&) = twice(->(&held) { CoachLock.with(mei, &held) }, -> { waiting_for_a_coach }, &)

    test "Withdraw tapped twice at once asks for the money once" do
      mei_earns(5_000)
      answers = behind_meis_lock { Withdraw.new(CoachProfile.find(mei.id), now: Time.current).call }
      assert_equal({ :done => 1, "S$50 is to be paid on Sun 13 Dec." => 1 }, answers.tally)
      assert_equal [ 5_000 ], withdrawals.pluck(:amount_cents)
    end

    test "two staff approving the same Sunday list at once send each payout once" do
      with_payments do
        StaffMember.create!(email: "wei.ling@hicoach.app", user: @user, approves_payouts: true)
        mei.bank_accounts.create!(recipient_id: "ben_mei", bank: "ocbc", last4: "5678")
        mei_earns(5_000)
        withdrawal = Withdraw.new(mei, now: Time.current).call
        travel_to t("2026-12-13 10:00")
        answers = behind_meis_lock { Payouts::Approve.new(staff: @user, now: Time.current, only: withdrawal).call }
        assert_equal({ :done => 1, Payouts::Approve::CHANGED => 1 }, answers.tally)
        assert_equal [ "sending", [ 5_000 ] ], [ withdrawal.reload.status, withdrawal.payouts.pluck(:amount_cents) ]
      end
    end

    # Three hours of Mei's tennis for S$300, Paid per lesson, with 4 weeks to use them.
    def buy_three_hours
      package = Package.create!(coach_profile: mei, sport: sports(:tennis), hours: 3, price_cents: 30_000)
      purchase = PackagePurchase.create!(package: package, coach_profile: mei, sport: package.sport, payer: @user, hours: 3,
                                         price_cents: 30_000, expiry_weeks: 4, payout: "per_lesson")
      ::Packages::Buy.grant(purchase, charged_cents: 30_000, now: Time.current)
    end

    def book(from)
      Lesson.create!(coach_profile: mei, sport: sports(:tennis), learner: @learner, payer: @user, starts_at: t(from), ends_at: t(from) + 1.hour,
                     status: "confirmed", created_via: "student_booking", rate_cents: 8000, cancellation_window_hours: 24)
    end

    def behind_the_row(record, &)
      waiting = -> do
        ActiveRecord::Base.connection.select_value(
          "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'"
        )
      end
      twice(->(&held) { record.class.find(record.id).with_lock(&held) }, waiting, &)
    end

    def earned(purchase) = CoachEarning.where(package_purchase_id: purchase.id).pluck(:source, :amount_cents)

    test "the job that ends lessons run twice at once pays for the credit a lesson used once" do
      with_payments do
        purchase = buy_three_hours
        lesson = book("2026-12-12 08:00")   # ends at 9:00 am
        travel_to t("2026-12-12 09:00")
        assert_equal [ lesson.id ], Lesson.where(status: "confirmed", ends_at: ..Time.current).ids, "the job would touch a lesson that isn't this test's"
        behind_the_row(lesson) { CardChargesJob.perform_now }
        assert_equal [ "completed", [ [ "package_credit_used", purchase.hour_cents ] ] ], [ lesson.reload.status, earned(purchase) ]
        assert_equal 60, purchase.reload.earned_minutes
      end
    end

    # One hour is booked for a lesson after the credit's last day. The two that expired are the coach's then;
    # the third is only once the lesson is taught.
    test "the hourly job run twice at once pays expired credit once, and never the hour a booked lesson holds" do
      purchase = buy_three_hours
      book("2027-01-20 10:00")
      assert_equal 120, purchase.credit_batch.reload.left_minutes

      travel_to t("2027-01-15 09:09")
      behind_the_row(purchase) { ::Packages::Earn.expired(now: Time.current) }
      assert_equal [ [ "package_credit_expired", purchase.hour_cents * 2 ] ], earned(purchase)
      assert_equal [ 120, 120, nil ], purchase.reload.values_at(:earned_minutes, :expired_minutes, :settled_at)
    end
  end
end
