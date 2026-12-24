# The credit a coach gives back for a lesson they taught (spec, "Coach-issued credit refunds"): any
# part of the lesson, in 5-minute steps, from its end until 2 weeks after it, and the amount can be
# changed until then (Waivable). The student gets it as credit with the coach; the coach's earnings for the
# lesson, HiCoach's fee and the distance charge stay as they were.
#
# A lesson that was cancelled with a charge, or that weather stopped, gives credit back through its
# cancellation or its weather report, which are Waivable too. So a lesson has one of the three.
class CreditRefund < ApplicationRecord
  belongs_to :lesson
  belongs_to :waived_by, class_name: "User", optional: true

  validates :lesson_id, uniqueness: true
  validates :waived_minutes, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true

  include Waivable

  # The amount is added to what the payer has (Credits::Settle).
  after_save { Credits::Settle.new(lesson, now: Time.current).call }

  # The lesson's, or one not saved yet for a lesson that can have one; nil for any other lesson: one
  # that isn't over, was free, has no one paying, was never paid for (here or in the old app), gives credit back another
  # way, or had money given back by HiCoach. A lesson past its end is still "confirmed" until it is charged, and stays so on a site with
  # payments off: it counts as taught, unless the student says the coach didn't show up, or reported weather,
  # and the coach hasn't answered: a report that is accepted gives credit back itself.
  def self.for(lesson, now:)
    taught = lesson.status == "completed" || (lesson.status == "confirmed" && lesson.ends_at <= now)
    return unless taught && lesson.payer_id && !Cancellations::Rules.free?(lesson)
    return if lesson.refunded_by_hicoach? || lesson.cancellation || lesson.weather_report ||
              lesson.no_show_report&.waiting? || lesson.student_weather_report&.waiting?
    return if lesson.unpaid_charge && !lesson.unpaid_charge.paid?
    return if lesson.paid_in_old_app == false

    lesson.credit_refund || new(lesson: lesson)
  end

  # The rules give nothing back for a lesson that was taught: all of it is the coach's choice.
  def rules_credit_back_minutes = 0
end
