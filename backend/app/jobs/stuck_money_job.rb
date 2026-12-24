# Every morning: money that has stopped moving, told to staff in one "Error report:" line, which emails them
# (docs/deploy/live.md, "Watching it"). The jobs that move it ask Airwallex again and again without a word, so a payout or
# a refund it never finishes, or a lesson whose hold it says it doesn't have, was tried for ever and nobody knew.
# It moves no money and changes nothing. Each payout, refund, lesson and class is told once. Lessons and classes wait while
# staff have stopped the cards themselves (Paused), and until the jobs have had the time to charge what waited.
class StuckMoneyJob < ApplicationJob
  # Without a change for this long (the lead's choice, 23 Dec 2026, until Joshua says otherwise).
  PAYOUT_AFTER = 3.days
  REFUND_AFTER = 7.days
  # Since the lesson or class ended, with its payment not settled.
  LESSON_AFTER = 1.day
  # The ids of each kind that are written out.
  SHOWN = 10
  # How long the jobs get to charge what waited once staff let the cards go on.
  CAUGHT_UP_AFTER = 1.hour

  class Stuck < StandardError; end

  queue_as :default

  def perform
    return unless Payments.on?

    now = Time.current
    found = { payouts: Payout.open.where(updated_at: ...(now - PAYOUT_AFTER)).order(:created_at),
              refunds: CardRefund.under_way.where(updated_at: ...(now - REFUND_AFTER)).order(:created_at),
              **unsettled(now) }.to_h { |kind, rows| [ kind, JobRun.untold("stuck", rows.to_a) ] }.reject { _2.empty? }
    return if found.empty?

    counts = found.map { |kind, rows| "#{rows.size} #{kind.to_s.singularize.pluralize(rows.size)}" }.to_sentence
    Rails.error.report(Stuck.new("Money that has stopped moving: #{counts}"), handled: true,
                       context: found.transform_values { |rows| rows.first(SHOWN).map(&:id) }.merge(what_it_means: MEANS.values_at(*found.keys).join(" ")))
    found.each_value { JobRun.told!("stuck", _1) }
  end

  MEANS = {
    payouts: "Payouts: Airwallex hasn't paid or refused them for 3 days, look at With Airwallex on the Payouts page.",
    refunds: "Refunds: Airwallex hasn't finished them for 7 days, look them up in Airwallex.",
    lessons: "Lessons: they ended over a day ago and their payment isn't settled, so the coach isn't paid.",
    classes: "Classes: they ended over a day ago and not every place is settled, so the coach isn't paid for those."
  }.freeze

  private

  def unsettled(now)
    return {} if Paused.cards_stopped_since?(now - CAUGHT_UP_AFTER)

    { lessons: unsettled_lessons(now), classes: unsettled_classes(now) }
  end

  # Not one that waits for a person: an answer to "the coach didn't show up", or a payer whose account is switched off.
  def unsettled_lessons(now)
    held = CardPayment.where(status: "held").for_lessons.select(:lesson_id)
    ended = Lesson.where(ends_at: ...(now - LESSON_AFTER))
    ended.where(status: "confirmed").or(ended.where(id: held))
         .where.not(id: NoShowReport.waiting.for_lessons.select(:lesson_id)).includes(:payer).order(:ends_at)
         .reject { Identity::Access.refused?(_1.payer) }
  end

  def unsettled_classes(now)
    GroupClass.where(status: "open", settled_at: nil, ends_at: ...(now - LESSON_AFTER)).includes(places: %i[payer no_show_report]).order(:ends_at)
              .reject { |made| made.places.any? { _1.no_show_report&.waiting? || Identity::Access.refused?(_1.payer) } }
  end
end
