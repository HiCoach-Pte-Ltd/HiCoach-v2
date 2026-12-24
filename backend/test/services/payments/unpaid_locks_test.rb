require "test_helper"
require "support/own_connections"

# What is owed for a lesson (an UnpaidCharge) settled two ways in the same moment (spec, "A lesson that is
# still unpaid"). Each side has its own database connection, as for real, so this test runs outside a
# transaction and clears up after itself. Wei Ling owes S$80 for an hour with Mei.
#
# The card's charge, a renewed package's credit, a disagreement decided for her and staff covering the
# coach all read what is owed under its lock, so the lesson is paid for one way and Mei earns once.
module Payments
  class UnpaidLocksTest < ActiveSupport::TestCase
    include OwnConnections

    self.use_transactional_tests = false

    def now = t("2026-12-16 08:45")
    def mei = coach_profiles(:mei)
    def tennis = sports(:tennis)
    def nina = users(:nina)

    setup do
      travel_to now
      @user = User.create!(email: "wei.ling@example.sg", name: "Wei Ling", password: "correct-horse", roles: [ "student" ])
      @learner = Learner.create!(name: "Wei Ling", user: @user)
      give_card(@user)
      @staff = StaffMember.create!(email: "nina@hicoach.app", user: nina, approves_payouts: true)
      @fake = Payments::Fake.new
      Payments.gateway = @fake
    end

    teardown do
      finish_threads
      Payments.gateway = nil
      lessons = Lesson.where(payer_id: @user.id)
      purchases = PackagePurchase.where(payer_id: @user.id)
      CoachEarning.where(lesson_id: lessons.select(:id)).or(CoachEarning.where(package_purchase_id: purchases.select(:id))).delete_all
      LeftOverPayment.where(card_payment_id: CardPayment.where(payer_id: @user.id).select(:id)).delete_all
      [ CreditUse, CardPayment, UnpaidCharge, Disagreement, LessonEvent, Notification ].each { _1.where(lesson_id: lessons.select(:id)).delete_all }
      Notification.where(user_id: @user.id).delete_all
      CreditBatch.where(payer_id: @user.id).delete_all
      lessons.delete_all
      purchases.delete_all
      Package.where(coach_profile_id: mei.id).delete_all
      PaymentCard.where(user_id: @user.id).delete_all
      @staff.delete
      @learner.delete
      @user.delete
    end

    # An hour with Mei on Tue 15 Dec, 10 to 11 am, S$80.
    def lesson(status)
      Lesson.create!(coach_profile: mei, sport: tennis, learner: @learner, payer: @user, starts_at: t("2026-12-15 10:00"),
                     ends_at: t("2026-12-15 11:00"), status: status, created_via: "student_booking", rate_cents: 8000,
                     cancellation_window_hours: 24)
    end

    # The lesson went ahead and her card said no at its end.
    def owed_lesson
      lesson("completed").tap { UnpaidCharge.create!(lesson: _1, payer: @user, amount_cents: 8000, reason: "issuer_declined") }
    end

    # 2 hours with Mei for S$150, paid to her as each hour is used, as a renewal has just bought them.
    def renewed_package
      package = Package.create!(coach_profile: mei, sport: tennis, hours: 2, price_cents: 15_000, payout: "per_lesson")
      purchase = PackagePurchase.create!(package: package, coach_profile: mei, sport: tennis, payer: @user, hours: 2, price_cents: 15_000,
                                         expiry_weeks: 52, payout: "per_lesson", status: "paid", paid_at: now, charged_cents: 15_000)
      CreditBatch.create!(payer: @user, coach_profile: mei, sport: tennis, source: "package", package_purchase: purchase, minutes: 120,
                          added_at: now, expires_on: Date.new(2027, 12, 15))
      purchase
    end

    # Pay now on "Your card", on its own connection.
    def pay_now = on_its_own_connection { Payments::Unpaid.pay(User.find(@user.id), now: now) }

    # The new credit pays what is owed, under Mei's lock as Packages::Buy.settle gives it.
    def pay_with_credit(purchase)
      on_its_own_connection { CoachLock.with(mei) { Packages::PayOwed.call(PackagePurchase.find(purchase.id), now: now) } }
    end

    # Stops whoever calls `name` on `target` just before it, until `go` is given. Yields [arrived, go].
    def stopping_before(target, name)
      arrived = Queue.new
      go = gate
      real = target.method(name)
      stopped = lambda do |*args, **options|
        arrived << true
        go.pop
        real.call(*args, **options)
      end
      target.stub(name, stopped) { yield arrived, go }
    end

    def finished(*threads)
      assert threads.all? { _1.join(15) }, "something is still waiting for a lock"
      assert_equal [ :done ] * threads.size, threads.map(&:value)
    end

    def earnings(lesson) = CoachEarning.where(lesson_id: lesson.id).order(:source).pluck(:source, :amount_cents)
    def waiting_for_a_row = ActiveRecord::Base.connection.select_value("SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'")

    # Pay now has read that she owes and is about to hold the money when the renewal's credit pays the lesson.
    test "credit pays the lesson while Pay now is on its way: the card takes nothing and Mei earns once" do
      lesson = owed_lesson
      purchase = renewed_package

      stopping_before(Payments::PlaceHold, :new) do |arrived, go|
        paying = pay_now
        assert arrived.pop(timeout: 5), "Pay now never got to its hold"
        finished(pay_with_credit(purchase))
        go << true
        finished(paying)
      end

      assert_empty @fake.captured, "the card paid for a lesson credit had paid"
      assert_equal [ "released" ], lesson.card_payments.pluck(:status)
      assert_equal lesson.card_payments.pluck(:intent_id), @fake.released
      assert_equal [ [ "package_credit_used", purchase.hour_cents ] ], earnings(lesson)
      assert_equal UnpaidCharge::CREDIT, lesson.reload.unpaid_charge.paid_to

      # Sent again, each of them: nothing more.
      finished(pay_now, pay_with_credit(purchase))
      assert_empty @fake.captured
      assert_equal 1, earnings(lesson).size
      assert_equal 60, CreditUse.where(lesson_id: lesson.id).sum(:minutes)
    end

    # Pay now holds the money and is asking Airwallex for it when the renewal's credit arrives.
    test "credit arrives while the card is being charged: it leaves the lesson to the card, and nothing waits for ever" do
      lesson = owed_lesson
      purchase = renewed_package

      stopping_before(@fake, :capture) do |arrived, go|
        paying = pay_now
        assert arrived.pop(timeout: 5), "Pay now never got to taking the money"
        finished(pay_with_credit(purchase))
        go << true
        finished(paying)
      end

      assert_equal [ 8000 ], @fake.captured.map(&:last)
      # S$80 less 3.6% (S$2.88) and S$1.
      assert_equal [ [ "lesson_charge", 7612 ] ], earnings(lesson)
      assert_equal [ true, nil ], lesson.reload.unpaid_charge.then { [ _1.paid?, _1.paid_to ] }
      assert_equal 0, CreditUse.where(lesson_id: lesson.id).count
      assert_equal 120, purchase.credit_batch.left_minutes

      finished(pay_now, pay_with_credit(purchase))
      assert_equal 1, @fake.captured.size
      assert_equal 1, earnings(lesson).size
    end

    # The renewal's credit is paying the lesson when Pay now holds the money and comes to take it.
    test "Pay now holds the money while credit is paying the lesson: it waits, takes nothing, and Mei earns once" do
      lesson = owed_lesson
      purchase = renewed_package

      stopping_before(Packages::Earn, :used) do |arrived, go|
        crediting = pay_with_credit(purchase)
        assert arrived.pop(timeout: 5), "the credit never got to paying the lesson"
        paying = pay_now
        wait_until("Pay now waits for the credit") { waiting_for_a_row == 1 }
        go << true
        finished(crediting, paying)
      end

      assert_empty @fake.captured, "the card paid for a lesson credit had paid"
      assert_equal [ "released" ], lesson.card_payments.pluck(:status)
      assert_equal [ [ "package_credit_used", purchase.hour_cents ] ], earnings(lesson)
      assert_equal UnpaidCharge::CREDIT, lesson.reload.unpaid_charge.paid_to
    end

    # Both presses of Pay now have marked it paid and come to tell Mei.
    test "two presses of Pay now in the same moment tell the coach once that she is paid" do
      charge = owed_lesson.unpaid_charge
      Payments::Unpaid.send(:tell_coach, charge)
      charge.update_columns(paid_at: now)
      tell = -> { on_its_own_connection { Payments::Unpaid.tell_coach_paid(UnpaidCharge.find(charge.id)) } }

      stopping_before(Notify, :record) do |arrived, go|
        first = tell.call
        assert arrived.pop(timeout: 5), "the first never got to telling Mei"
        second = tell.call
        wait_until("the second waits for the first") { waiting_for_a_row == 1 }
        2.times { go << true }
        finished(first, second)
      end

      assert_equal 1, Notification.where(user: mei.user, kind: "lesson_paid_later").count
    end

    # Her bank asked her to approve the late payment. As she approves it, Airwallex takes the money and says so
    # (Sync) in the moment the renewal's credit pays the lesson and lets that approval go.
    test "credit pays the lesson as Airwallex says her approved payment went through: both finish, and Mei earns once" do
      lesson = owed_lesson
      purchase = renewed_package
      @fake.needs_action = true
      payment = Payments::PlaceHold.new(lesson, now: now).call
      assert_equal "needs_action", payment.status
      @fake.intent_becomes(payment.intent_id, "SUCCEEDED")

      stopping_before(Packages::Earn, :used) do |arrived, go|
        crediting = pay_with_credit(purchase)
        assert arrived.pop(timeout: 5), "the credit never got to paying the lesson"
        syncing = on_its_own_connection { Payments::Sync.new(CardPayment.find(payment.id), now: now).call }
        wait_until("Airwallex's message waits for the credit") { waiting_for_a_row == 1 }
        go << true
        finished(crediting, syncing)
      end

      assert_equal [ [ "package_credit_used", purchase.hour_cents ] ], earnings(lesson)
      assert_equal UnpaidCharge::CREDIT, lesson.reload.unpaid_charge.paid_to
    end

    # Pay now has read that she owes and is about to hold the money when staff decide she owes nothing.
    test "a disagreement is decided for her while Pay now is on its way: the card takes nothing and Mei earns nothing" do
      lesson = owed_lesson
      disagreement = Disagreement.create!(lesson: lesson, side: "student", opened_by: @user, opened_at: now, reason: "It was rained off.")
      decide = lambda do
        on_its_own_connection do
          Disagreements::Decide.new(Disagreement.find(disagreement.id), choice: "refunded-60", decision: "It was.", by: User.find(nina.id), now: now).call
        end
      end

      stopping_before(Payments::PlaceHold, :new) do |arrived, go|
        paying = pay_now
        assert arrived.pop(timeout: 5), "Pay now never got to its hold"
        finished(decide.call)
        go << true
        finished(paying)
      end

      assert_empty @fake.captured, "the card paid for a lesson she no longer owed for"
      assert_equal [ "released" ], lesson.card_payments.pluck(:status)
      assert_empty earnings(lesson)
      assert_equal UnpaidCharge::NOBODY, lesson.reload.unpaid_charge.paid_to

      finished(pay_now)
      assert_empty @fake.captured
    end

    # CardChargesJob has read that her account is on and is asking Airwallex for the money. Staff switch the
    # account off and have HiCoach pay Mei for the lesson, and that isn't saved yet when the money arrives.
    test "the account is switched off and the lesson covered while its charge is being taken: Mei earns once" do
      lesson = lesson("confirmed")
      Payments::PlaceHold.new(lesson, now: now).call
      charge = cover = nil

      stopping_before(Credits::Settle, :new) do |covering, save|
        stopping_before(@fake, :capture) do |taking, take|
          charge = on_its_own_connection { Payments::Charge.new(Lesson.find(lesson.id), now: now).call }
          assert taking.pop(timeout: 5), "the charge never got to taking the money"
          User.where(id: @user.id).update_all(switched_off_at: now)
          cover = on_its_own_connection { SwitchedOff.cover(Lesson.find(lesson.id), by: User.find(nina.id), now: now) }
          assert covering.pop(timeout: 5), "the cover never began"
          take << true
          wait_until("the charge waits for the cover") { waiting_for_a_row == 1 }
          save << true
        end
      end
      finished(charge, cover)

      assert_equal [ 8000 ], @fake.captured.map(&:last)
      assert_equal [ [ "lesson_charge", 7612 ] ], earnings(lesson), "Mei was paid by HiCoach and from the card"
      # HiCoach paid Mei, and the card's money is HiCoach's: nothing is owed.
      assert_equal [ true, true ], lesson.reload.unpaid_charge.then { [ _1.covered?, _1.paid? ] }

      error = assert_raises(Admin::Refused) { SwitchedOff.cover(Lesson.find(lesson.id), by: nina, now: now) }
      assert_equal "HiCoach has paid the coach for that lesson already.", error.message
      assert_nil Payments::Charge.new(Lesson.find(lesson.id), now: now).call
      assert_equal 1, earnings(lesson).size
    end
  end
end
