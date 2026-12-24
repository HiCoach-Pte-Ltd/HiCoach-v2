# Every hour while payments are on: Airwallex is asked where each dispute that isn't over stands (Payments::Chargeback).
# Its message says so at once; this is for a message that never arrived, which would leave money the bank took back in
# the coach's wallet for good.
#
# One that is over can be reopened (Airwallex, "How disputes work": American Express does it after a won one, on word from
# the cardholder), so those that ended in the last 90 days are asked about too, in the run after 4 am.
#
# Once Airwallex gives no answer, the rest wait for the next run, which takes them in another order (as in CardRefundsJob).
# One it answers about with a refusal (404, say) is asked about again and again, and once that has gone on for a day staff
# are told, once for each dispute. When it has answered in between, the next time is told of anew.
#
# Last, Airwallex's list of the disputes that changed lately is read, for one HiCoach never heard of because its first
# message was lost: every hour those of the last 3 days, and in the run after 4 am those of the last 90. Also when one of
# the others gave no answer, or one Airwallex never answers about would keep a new one from being found.
class DisputesJob < ApplicationJob
  OVER_AT_HOUR = 4
  OVER_FOR = 90.days
  # Refused for this long: about 24 tries, or two nights for one that is over.
  REFUSED_FOR = 23.hours
  LATELY = 3.days

  class Refused < StandardError; end

  queue_as :default

  def perform
    return unless Payments.on?

    @refused = {}
    ask_about(to_ask_about.pluck(:airwallex_id))
    ask_about(never_heard_of)
    tell_of_refused(@refused, Time.current)
  end

  private

  def ask_about(ids)
    ids.shuffle.each do |id|
      Payments::Chargeback.new(id, now: Time.current).call
      JobRun.where(name: [ since(id), told(id) ]).delete_all
    rescue Payments::Unavailable => e
      Rails.logger.warn("DisputesJob: dispute #{id} left for the next run: #{e.message}")
      break if e.is_a?(Payments::OutOfReach)

      @refused[id] = e
    rescue StandardError => e
      # An answer that can't be read: the disputes after it are still asked about.
      Rails.error.report(e, handled: true, context: { dispute_not_asked_after: id })
    end
  end

  def nightly? = Time.current.hour == OVER_AT_HOUR

  # Since when Airwallex refuses to say anything about it, and when staff were told, by name (JobRun).
  def since(id) = "dispute_refused_#{id}"
  def told(id) = "told_dispute_refused_#{id}"

  def tell_of_refused(refused, now)
    refused.each_key { JobRun.finished!(since(_1), at: now) unless JobRun.finished_at(since(_1)) }
    ids = refused.keys.select { JobRun.finished_at(since(_1)) <= now - REFUSED_FOR && !JobRun.finished_at(told(_1)) }.sort
    return if ids.empty?

    Rails.error.report(Refused.new("Airwallex refuses to say how #{ids.size} #{"dispute".pluralize(ids.size)} #{ids.one? ? "stands" : "stand"}: #{refused[ids.first].message}"),
                       handled: true, context: { disputes: ids, what_it_means: WHAT_IT_MEANS })
    ids.each { JobRun.finished!(told(_1), at: now) }
  end

  WHAT_IT_MEANS = "HiCoach doesn't know whether the bank took the money, gave it back or waits for an answer. The coach's wallet stays as it was at " \
                  "Airwallex's last answer. Look the dispute up by its id in Airwallex's web app and compare it with Disputes in the panel. If the bank " \
                  "waits for an answer, give it in the web app. If it has moved on, or isn't there, send this line to Claude before you refund or settle " \
                  "anything for it. When every dispute is refused, it can be HiCoach's own access at Airwallex. You are told once for each dispute".freeze

  # A dispute's row changes only when what Airwallex says does, so the last change of one that is over is its end.
  def to_ask_about
    return CardDispute.still_open unless nightly?

    CardDispute.still_open.or(CardDispute.where(updated_at: OVER_FOR.ago..))
  end

  def never_heard_of
    ids = Payments.gateway.disputes_changed_since((nightly? ? OVER_FOR : LATELY).ago)
    ids - CardDispute.where(airwallex_id: ids).pluck(:airwallex_id)
  rescue Payments::Unavailable => e
    Rails.logger.warn("DisputesJob: Airwallex's list of disputes not read: #{e.message}")
    []
  end
end
