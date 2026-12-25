require "test_helper"

# Airwallex is down, or answers so slowly that every question waits its full time: the payouts' and refunds' jobs don't
# ask it about each one, so that they leave the shared threads to the others (Claude's choice, 24 Dec 2026).
class AirwallexOutageTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @asked = []
    travel_to t("2026-12-13 10:20")
  end

  def payouts(count, status, **with)
    withdrawal = Withdrawal.create!(coach_profile: coach_profiles(:daniel), amount_cents: 100, requested_at: 1.day.ago, paid_on: Date.current, status: "sending")
    count.times.map do |i|
      Payout.create!({ withdrawal: withdrawal, staff: users(:lisa), amount_cents: 100, recipient_id: "ben_1", bank: "dbs", last4: "4321",
                       request_id: SecureRandom.uuid, status: status, created_at: 1.hour.ago }.merge(with))
    end
  end

  # Every question to the gateway by this name is written down. down: the ids it gives no answer about, or :all.
  def asking(fake, question, down: [], &block)
    answer = lambda do |id, *|
      @asked << id
      raise Payments::OutOfReach, "Net::ReadTimeout" if down == :all || down.include?(id)
    end
    fake.stub(question, answer, &block)
  end

  test "while Airwallex is down a run asks about one payout to send and one sent, however many wait" do
    with_payments do |fake|
      payouts(5, "starting")
      payouts(5, "failed", failed_at: 10.minutes.ago)
      asking(fake, :find_payout, down: :all) { PayoutsJob.perform_now }
      assert_equal 2, @asked.size
    end
  end

  test "a payout Airwallex never answers about doesn't keep the others from being asked about" do
    with_payments do |fake|
      ids = payouts(6, "failed", failed_at: 10.minutes.ago).map(&:request_id)
      asking(fake, :find_payout, down: [ ids.min ]) { 60.times { PayoutsJob.perform_now } }
      assert_equal ids.sort, @asked.uniq.sort
    end
  end

  test "a payout Airwallex refused is asked about every 5 minutes for an hour, then up to 3 times an hour, for 3 days" do
    with_payments do |fake|
      payouts(1, "failed", failed_at: Time.current)
      times = lambda do |from, to|
        @asked.clear
        asking(fake, :find_payout) do
          # As config/recurring.yml runs it: at 4, 9, 14 minutes past, and so on.
          (from.to_i..to.to_i).step(60) { |at| travel_to(Time.zone.at(at)) { PayoutsJob.perform_now if Time.current.min % 5 == 4 } }
        end
        @asked.size
      end
      start = Time.current
      assert_equal 12, times.call(start, start + 59.minutes)
      assert_equal 9, times.call(start + 61.minutes, start + 4.hours)
      assert_equal 0, times.call(start + 3.days + 1.minute, start + 3.days + 2.hours)
    end
  end

  # A run of over 5 minutes makes the queue drop the next one, so they come 10 minutes apart: 15 at most (duration).
  test "with runs that take long, a payout Airwallex refused is still asked about every hour" do
    with_payments do |fake|
      start = Time.current
      payouts(1, "failed", failed_at: start)
      [ 5, 10, 15 ].product([ 0, 4, 6, 9, 14 ]).each do |apart, later|
        asking(fake, :find_payout) do
          (1..5).each do |hour|
            @asked.clear
            (later % apart).step(59, apart) { |minutes| travel_to(start + hour.hours + minutes.minutes) { PayoutsJob.perform_now } }
            assert_operator @asked.size, :>=, 1, "runs #{apart} minutes apart, #{later} minutes after the hour"
          end
        end
      end
    end
  end

  test "one run at a time of each job that asks Airwallex every 5 minutes, and none waits for another job's" do
    jobs = [ CardChargesJob, CardHoldsJob, ClassPaymentsJob, PayoutsJob ]
    jobs.each { assert_equal [ 1, :discard, 15.minutes ], [ _1.concurrency_limit, _1.concurrency_on_conflict, _1.concurrency_duration ], _1.name }
    assert_equal jobs.size, jobs.map { _1.new.concurrency_key }.uniq.size
  end

  test "while Airwallex is down a run asks about one refund" do
    with_payments do |fake|
      card = give_card(users(:lisa))
      Lesson.where(payer: users(:lisa)).limit(2).each do |lesson|
        payment = CardPayment.create!(lesson: lesson, payer: lesson.payer, payment_card: card, status: "charged", amount_cents: 8000, charged_cents: 8000,
                                      intent_id: "int_#{SecureRandom.hex(4)}", settled_at: 1.hour.ago)
        CardRefund.create!(card_payment: payment, amount_cents: 4000, status: "sent", airwallex_id: "rfd_#{SecureRandom.hex(4)}")
      end
      assert_equal 2, CardRefund.under_way.count
      asking(fake, :refund, down: :all) { CardRefundsJob.perform_now }
      assert_equal 1, @asked.size
    end
  end
end
