# Every 5 minutes while payments are on (spec, "Payouts and earnings", 9 Dec 2026):
#
# - An approved payout that hasn't reached Airwallex yet is sent again (Payouts::Send looks for the
#   transfer first, so nothing is sent twice).
# - A payout with Airwallex is asked after, in case Airwallex's message about it never came; so is
#   one paid in the last few days, because a coach's bank can still turn a paid transfer away, and one that failed in
#   them with no transfer found, because it can have been made all the same: often in its first hour, then every hour.
# - One that fails for a reason nobody expected is reported, and the rest are still sent and asked after.
# - Once Airwallex gives no answer, the rest wait for the next run: with a slow Airwallex, asking about each would take
#   the shared threads from the card holds and charges. The order is another one each time, so that a payout Airwallex
#   never answers about can't keep the others waiting for good.
class PayoutsJob < ApplicationJob
  include KeepsFailures

  queue_as :default
  # A run can take longer than the 5 minutes to the next. duration: a run that died keeps the others off for this long,
  # and up to 10 minutes more, until the queue next clears old locks.
  limits_concurrency to: 1, key: "payouts", duration: 15.minutes, on_conflict: :discard

  # A new payout is left to its own SendPayoutJob for this long.
  LEFT_TO_ITS_JOB = 2.minutes
  WATCHED_FOR = 3.days
  # One with no transfer found, most often plainly refused, after its first hour: in the first 15 minutes of each hour since it
  # failed. Not 5: while runs take longer than that, every second one is dropped, and could be the one.
  EVERY_HOUR = "failed_at > :first_hour OR MOD(EXTRACT(EPOCH FROM :now - failed_at), 3600) < 900".freeze

  # Whether every one could be sent or asked about.
  def perform
    return unless Payments.on?

    @all_done = true
    now = Time.current
    each_until_out_of_reach(Payout.where(status: "starting").where(created_at: ..(now - LEFT_TO_ITS_JOB))) do |payout|
      Payouts::Send.new(payout, now: now).call
    end
    lately = now - WATCHED_FOR
    unheard = Payout.where(status: "failed", airwallex_id: nil, failed_at: lately..).where(EVERY_HOUR, now: now, first_hour: now - 1.hour)
    each_until_out_of_reach(Payout.where(status: "sent").or(Payout.where(status: "paid", paid_at: lately..)).or(unheard)) do |payout|
      Payouts::Sync.new(payout, now: now).call
    end
    @all_done
  end

  private

  def each_until_out_of_reach(payouts)
    payouts.to_a.shuffle.each do |payout|
      take_up("Payout #{payout.id}")
      yield payout
    rescue Payments::Unavailable => e
      Rails.logger.warn("PayoutsJob: payout #{payout.id} left for the next run: #{e.message}")
      @all_done = false
      not_done("Payout #{payout.id}", e)
      break stop_early if e.is_a?(Payments::OutOfReach)
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { payout_not_brought_up_to_date: "Payout #{payout.id}" })
      @all_done = false
    end
  end
end
