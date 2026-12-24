# Every hour while payments are on: Airwallex is asked where each dispute that isn't over stands (Payments::Chargeback).
# Its message says so at once; this is for a message that never arrived, which would leave money the bank took back in
# the coach's wallet for good.
#
# One that is over can be reopened (Airwallex, "How disputes work": American Express does it after a won one, on word from
# the cardholder), so those that ended in the last 90 days are asked about too, in the run after 4 am.
#
# Once Airwallex gives no answer, the rest wait for the next run, which takes them in another order (as in CardRefundsJob).
# One it answers about with a refusal (404, say) is asked about again and again, and once that has gone on for a day staff
# are told, once for each dispute, and again each week while it lasts. When it has answered in between, the next time is
# told of anew.
#
# Last, Airwallex's list of the disputes that changed lately is read, for one HiCoach never heard of because its first
# message was lost: every hour those of the last 3 days, and in the run after 4 am those of the last 90. Also when one of
# the others gave no answer, or one Airwallex never answers about would keep a new one from being found. When Airwallex
# refuses for a day to give the list, or gives one that can't be read whole, staff are told of that too.
#
# shortcut: a list that can't be read only for the 90 days (1,000 disputes, a full page) is a line in the log, as the next
# hour's shorter list comes. Read more than one page when that happens.
class DisputesJob < ApplicationJob
  include KeepsFailures

  OVER_AT_HOUR = 4
  OVER_FOR = 90.days
  # Refused for this long: about 24 tries, or two nights for one that is over.
  REFUSED_FOR = 23.hours
  # Told again after this long while it lasts: a line in the log can bring no email, as all lines together bring one an hour.
  TOLD_AGAIN_AFTER = 7.days
  LATELY = 3.days
  # The list, among the ids of the disputes that are refused.
  LIST = "list"

  class Refused < StandardError; end

  queue_as :default

  def perform
    return unless Payments.on?

    @refused = {}
    ask_about(to_ask_about.pluck(:airwallex_id))
    ask_about(never_heard_of)
    tell_of_refused(Time.current)
  end

  private

  def ask_about(ids)
    known = CardDispute.where(airwallex_id: ids).pluck(:airwallex_id, :id).to_h
    ids.shuffle.each do |id|
      take_up("CardDispute #{known[id]}")
      Payments::Chargeback.new(id, now: Time.current).call
      answered(id)
    rescue Payments::Unavailable => e
      Rails.logger.warn("DisputesJob: dispute #{id} left for the next run: #{e.message}")
      failed(known[id], e)
      break stop_early if e.is_a?(Payments::OutOfReach)

      @refused[id] = e
    rescue StandardError => e
      # An answer that can't be read: the disputes after it are still asked about.
      Rails.error.report(e, handled: true, context: { dispute_not_asked_after: id })
      failed(known[id], e)
    end
  end

  # For the panel's Timed work page. One HiCoach never heard of has no row to name, so the run says that it isn't done.
  def failed(known, error) = known ? not_done("CardDispute #{known}", error) : stop_early

  def nightly? = Time.current.hour == OVER_AT_HOUR

  # Since when Airwallex refuses to say anything about it (or to give the LIST), and when staff were told, by name (JobRun).
  def since(id) = "dispute_refused_#{id}"
  def told(id) = "told_dispute_refused_#{id}"

  def answered(id) = JobRun.where(name: [ since(id), told(id) ]).delete_all

  def tell_of_refused(now)
    @refused.each_key { JobRun.finished!(since(_1), at: now) unless JobRun.finished_at(since(_1)) }
    due = @refused.keys.select { JobRun.finished_at(since(_1)) <= now - REFUSED_FOR && !JobRun.finished_at(told(_1))&.after?(now - TOLD_AGAIN_AFTER) }.sort
    return if due.empty?

    # In one line, as staff are emailed about one an hour.
    ids = due - [ LIST ]
    said = []
    said << [ "HiCoach can't read Airwallex's list of disputes: #{@refused[LIST].message}", LIST_MEANS ] if due.include?(LIST)
    said << [ "Airwallex refuses to say how #{ids.size} #{"dispute".pluralize(ids.size)} #{ids.one? ? "stands" : "stand"}: #{@refused[ids.first].message}", WHAT_IT_MEANS ] if ids.any?
    line, meaning = said.transpose.map { _1.join(". ") }
    Rails.error.report(Refused.new(line), handled: true, context: { disputes: ids, what_it_means: meaning })
    due.each { JobRun.finished!(told(_1), at: now) }
  end

  LIST_MEANS = "HiCoach reads it for disputes whose first message from Airwallex got lost, and can miss one until it can read it whole. Compare the disputes in " \
               "Airwallex's web app with Disputes in the panel, and send this line to Claude with the id of any that is missing there. You are told again each week while it lasts".freeze

  WHAT_IT_MEANS = "HiCoach doesn't know whether the bank took the money, gave it back or waits for an answer. The coach's wallet stays as it was at " \
                  "Airwallex's last answer. Look the dispute up by its id in Airwallex's web app and compare it with Disputes in the panel. If the bank " \
                  "waits for an answer, give it in the web app. If it has moved on, or isn't there, send this line to Claude before you refund or settle " \
                  "anything for it. When every dispute is refused, it can be HiCoach's own access at Airwallex. You are told again each week while it lasts".freeze

  # A dispute's row changes only when what Airwallex says does, so the last change of one that is over is its end.
  def to_ask_about
    return CardDispute.still_open unless nightly?

    CardDispute.still_open.or(CardDispute.where(updated_at: OVER_FOR.ago..))
  end

  def never_heard_of
    ids = Payments.gateway.disputes_changed_since((nightly? ? OVER_FOR : LATELY).ago)
    if ids.all? then answered(LIST)
    else
      stop_early
      @refused[LIST] = Payments::Unavailable.new("a dispute in it has no id")
    end
    ids = ids.compact
    ids - CardDispute.where(airwallex_id: ids).pluck(:airwallex_id)
  rescue Payments::Unavailable => e
    Rails.logger.warn("DisputesJob: Airwallex's list of disputes not read: #{e.message}")
    stop_early
    @refused[LIST] = e unless e.is_a?(Payments::OutOfReach)
    []
  end
end
