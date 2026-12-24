# Every morning: Airwallex's list of what moved is compared with HiCoach's records (Payments::CompareBooks), and staff are
# told of any difference, also of one cent, in one "Error report:" line, which emails them (docs/deploy/live.md,
# "Watching it"). When all is equal nobody is told. It moves no money.
#
# Each day is compared once, when it is over by a day so that Airwallex's list has it all, so a difference is told once. A
# day missed, because Airwallex couldn't be reached, is taken in by the next run. Fees, and a list that can't be read, are
# looked at once a week: they would be the same every day.
#
# First it adds what the Month page's lines miss (MoneyMove.add_missing), without Airwallex.
class BooksJob < ApplicationJob
  SETTLES_IN = 1.day
  WEEKLY = 7.days
  # Staff are told that the list couldn't be read when this many days wait for it: a key that may not read it, say.
  UNREAD_AFTER = 3.days
  # A comparison never goes back further than this, after a long stop.
  AT_MOST = 31.days
  # The differences written out; the rest are counted.
  SHOWN = 20

  # Until when each was compared, by name (JobRun).
  DAYS = "books_compared_until".freeze
  FEES = "airwallex_fees_compared_until".freeze
  UNREAD = "books_not_compared_told".freeze

  class Differ < StandardError; end
  class LinesMissing < StandardError; end

  queue_as :default

  def perform
    return unless Payments.on?

    add_month_lines

    to = (Time.current - SETTLES_IN).beginning_of_day
    from = since(DAYS, to - 1.day, to)
    return if from >= to

    fees_from = since(FEES, to - WEEKLY, to)
    fees_from = nil if to - fees_from < WEEKLY
    found = Payments::CompareBooks.new(from: from, to: to, fees_from: fees_from).call
    unread = found[:not_compared].presence if tell_unread?
    tell(found[:differences] + unread.to_a + found[:fees], from, to)

    JobRun.finished!(DAYS, at: to)
    JobRun.finished!(FEES, at: to) if fees_from
    JobRun.finished!(UNREAD, at: Time.current) if unread
  rescue Payments::Unavailable => e
    Rails.logger.warn("BooksJob: left for the next run: #{e.message}")
    not_read(e, from, to)
  end

  private

  def add_month_lines
    left = MoneyMove.add_missing
    raise LinesMissing, "The Month page's lines don't match #{left.first(SHOWN).map { "#{_1.model} #{_1.id}" }.join(', ')}" if left.any?
  rescue StandardError => e
    Rails.error.report(e, handled: true, context: { what_it_means: "No money was moved. The Month page says in red that it can't be used yet. Send this line to Claude" })
  end

  def tell_unread? = (JobRun.finished_at(UNREAD) || Time.at(0)) <= WEEKLY.ago

  # The first day that waits is kept, or a list that never could be read would always be one day behind.
  def not_read(error, from, to)
    JobRun.finished!(DAYS, at: from)
    return unless to - from >= UNREAD_AFTER && tell_unread?

    tell([ "nothing could be compared, as Airwallex's list couldn't be read (#{error.message}). If it says 401 or 403, HiCoach's Airwallex key " \
           "needs the permission to read financial transactions" ], from, to)
    JobRun.finished!(UNREAD, at: Time.current)
  end

  def since(name, first, to) = [ JobRun.finished_at(name) || first, to - AT_MOST ].max

  def tell(sentences, from, to)
    return if sentences.empty?

    more = sentences.size - SHOWN
    listed = sentences.first(SHOWN) + (more.positive? ? [ "and #{more} more" ] : [])
    days = [ from, to - 1.day ].map { _1.to_date.iso8601 }.uniq.join(" to ")
    Rails.error.report(Differ.new("Airwallex and HiCoach differ, #{days}: #{listed.join('. ')}"), handled: true,
                       context: { what_it_means: "No money was moved. Look up each id in Airwallex, and send this line to Claude" })
  end
end
